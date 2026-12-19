import type { Request, RequestHandler } from "express";
import { AuthError, invalidSession } from "./errors.js";
import { AuthService } from "./service.js";

const bearerToken = (request: Request): string | undefined => {
  const authorization = request.header("authorization");
  if (!authorization?.startsWith("Bearer ")) return undefined;
  return authorization.slice("Bearer ".length).trim();
};

export const requireAdmin = (service: AuthService): RequestHandler =>
  async (request, _response, next) => {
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
  };
