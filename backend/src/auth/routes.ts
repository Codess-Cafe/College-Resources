import { Router, type Request, type Response, type NextFunction } from "express";
import type { ServerConfig } from "../config.js";
import { AuthError, invalidCredentials, invalidSession } from "./errors.js";
import { AuthService } from "./service.js";
import type { AccountIntent, IssuedSession } from "./types.js";

interface GoogleBody {
  idToken?: unknown;
  authorizationCode?: unknown;
  codeVerifier?: unknown;
  redirectUri?: unknown;
  accountIntent?: unknown;
}

interface RefreshBody {
  refreshToken?: unknown;
}

const isString = (value: unknown): value is string =>
  typeof value === "string" && value.trim().length > 0;

const accountIntent = (value: unknown): AccountIntent => {
  if (value === undefined || value === "user") return "user";
  if (value === "contributor") return "contributor";
  if (value === "admin") return "admin";
  throw new AuthError(400, "invalid_account_intent", "Unsupported account intent.");
};

const bearerToken = (request: Request): string | undefined => {
  const authorization = request.header("authorization");
  if (!authorization?.startsWith("Bearer ")) return undefined;
  return authorization.slice("Bearer ".length).trim();
};

export const createAuthRouter = (
  service: AuthService,
  config: ServerConfig,
): Router => {
  const router = Router();
  const cookieOptions = {
    httpOnly: true,
    secure: config.nodeEnv === "production",
    sameSite: config.authCookieSameSite,
    path: "/api/v1/auth",
    maxAge: config.refreshTtlSeconds * 1000,
  } as const;

  const enforceAllowedOrigin = (
    request: Request,
    _response: Response,
    next: NextFunction,
  ): void => {
    const origin = request.header("origin");
    if (origin && !config.frontendOrigins.includes(origin)) {
      next(new AuthError(403, "origin_not_allowed", "Request origin is not allowed."));
      return;
    }
    next();
  };

  const respondWithSession = (
    response: Response,
    session: IssuedSession,
    request: Request,
  ): void => {
    const nativeTransport = request.header("x-auth-transport") === "native";
    response.setHeader("Cache-Control", "no-store");
    response.cookie(config.authCookieName, session.refreshToken, cookieOptions);
    response.status(200).json({
      accessToken: session.accessToken,
      expiresIn: session.expiresIn,
      ...(nativeTransport ? { refreshToken: session.refreshToken } : {}),
      user: session.user,
    });
  };

  router.post(
    "/auth/google",
    enforceAllowedOrigin,
    async (request, response, next) => {
      try {
        const body = (request.body ?? {}) as GoogleBody;
        const intent = accountIntent(body.accountIntent);
        let session: IssuedSession;
        if (isString(body.idToken)) {
          session = await service.signInWithIdToken(body.idToken, intent);
        } else if (
          isString(body.authorizationCode) &&
          isString(body.codeVerifier) &&
          isString(body.redirectUri)
        ) {
          if (!config.allowedRedirectUris.includes(body.redirectUri)) {
            throw new AuthError(
              400,
              "redirect_uri_not_allowed",
              "The OAuth redirect URI is not allowed.",
            );
          }
          session = await service.signInWithAuthorizationCode({
            authorizationCode: body.authorizationCode,
            codeVerifier: body.codeVerifier,
            redirectUri: body.redirectUri,
            intent,
          });
        } else {
          throw invalidCredentials();
        }
        respondWithSession(response, session, request);
      } catch (error) {
        next(error);
      }
    },
  );

  router.post(
    "/auth/refresh",
    enforceAllowedOrigin,
    async (request, response, next) => {
      try {
        const body = (request.body ?? {}) as RefreshBody;
        const refreshToken =
          request.cookies?.[config.authCookieName] ??
          (isString(body.refreshToken) ? body.refreshToken : undefined);
        if (!refreshToken) throw invalidSession();
        respondWithSession(response, await service.refresh(refreshToken), request);
      } catch (error) {
        next(error);
      }
    },
  );

  router.post(
    "/auth/logout",
    enforceAllowedOrigin,
    async (request, response, next) => {
      try {
        const body = (request.body ?? {}) as RefreshBody;
        const refreshToken =
          request.cookies?.[config.authCookieName] ??
          (isString(body.refreshToken) ? body.refreshToken : undefined);
        await service.logout(refreshToken);
        response.clearCookie(config.authCookieName, {
          httpOnly: cookieOptions.httpOnly,
          secure: cookieOptions.secure,
          sameSite: cookieOptions.sameSite,
          path: cookieOptions.path,
        });
        response.status(204).end();
      } catch (error) {
        next(error);
      }
    },
  );

  router.get("/me", async (request, response, next) => {
    try {
      const token = bearerToken(request);
      if (!token) throw invalidSession();
      response.setHeader("Cache-Control", "no-store");
      response.status(200).json(await service.authenticateAccessToken(token));
    } catch (error) {
      next(error);
    }
  });

  router.use("/admin", async (request, _response, next) => {
    try {
      const token = bearerToken(request);
      if (!token) throw invalidSession();
      const user = await service.authenticateAccessToken(token);
      if (user.role !== "admin") {
        throw new AuthError(
          403,
          "admin_required",
          "Administrator access is required.",
        );
      }
      next();
    } catch (error) {
      next(error);
    }
  });

  return router;
};
