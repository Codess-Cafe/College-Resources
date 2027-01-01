import cookieParser from "cookie-parser";
import cors from "cors";
import express, { type ErrorRequestHandler } from "express";
import type { ServerConfig } from "./config.js";
import { AuthError } from "./auth/errors.js";
import { requireAdmin } from "./auth/admin_authorization.js";
import { createAuthRouter } from "./auth/routes.js";
import { AuthService } from "./auth/service.js";
import { createInstitutionRouter } from "./institutions/routes.js";
import { InstitutionService } from "./institutions/service.js";
import type { InstitutionStore } from "./institutions/types.js";
import { requireContributor } from "./auth/admin_authorization.js";
import { createInstitutionAccessRouter } from "./institution_access/routes.js";
import { InstitutionAccessService } from "./institution_access/service.js";
import type { InstitutionAccessStore } from "./institution_access/types.js";
import { createInstitutionRequestRouter } from "./institution_requests/routes.js";
import { InstitutionRequestService } from "./institution_requests/service.js";
import type { InstitutionRequestStore } from "./institution_requests/types.js";
import { createContributionRouter } from "./contributions/routes.js";
import type { ContributionService } from "./contributions/service.js";

export const createApp = (
  service: AuthService,
  config: ServerConfig,
  institutionStore: InstitutionStore,
  institutionAccessStore: InstitutionAccessStore,
  contributionService?: ContributionService,
  integration?: express.Router,
  institutionRequestStore?: InstitutionRequestStore,
) => {
  const app = express();
  app.disable("x-powered-by");
  if (config.nodeEnv === "production") {
    app.set("trust proxy", 1);
    app.use((request, response, next) => {
      if (!request.secure) {
        response.status(426).json({
          error: {
            code: "https_required",
            message: "Use HTTPS for authentication requests.",
          },
        });
        return;
      }
      next();
    });
  }
  app.use(
    cors({
      credentials: true,
      exposedHeaders: ["Accept-Ranges","Content-Range","Content-Length"],
      origin(origin, callback) {
        if (!origin || config.frontendOrigins.includes(origin)) {
          callback(null, true);
          return;
        }
        callback(new AuthError(403, "origin_not_allowed", "Request origin is not allowed."));
      },
    }),
  );
  app.use(express.json({ limit: "16kb" }));
  app.use(cookieParser());
  app.get("/health", (_request, response) => response.status(200).json({ status: "ok" }));
  app.use("/api/v1/admin", requireAdmin(service));
  app.use("/api/v1/contributor", requireContributor(service));
  app.use("/api/v1", createAuthRouter(service, config));
  app.use(
    "/api/v1",
    createInstitutionRouter(new InstitutionService(institutionStore)),
  );
  app.use(
    "/api/v1",
    createInstitutionAccessRouter(
      new InstitutionAccessService(institutionAccessStore),
    ),
  );
  if (institutionRequestStore) {
    app.use(
      "/api/v1",
      createInstitutionRequestRouter(
        service,
        new InstitutionRequestService(institutionRequestStore),
      ),
    );
  }
  if (integration) app.use("/api/v1", integration);
  if (contributionService) {
    app.use(
      "/api/v1",
      createContributionRouter(service, contributionService),
    );
  }
  app.use((_request, response) =>
    response.status(404).json({ error: { code: "not_found", message: "Not found." } }),
  );
  const errors: ErrorRequestHandler = (error, request, response, _next) => {
    if (error instanceof AuthError) {
      response.status(error.status).json({
        error: { code: error.code, message: error.message },
      });
      return;
    }
    const name = error instanceof Error ? error.name : "UnknownError";
    const code =
      typeof error === "object" &&
      error !== null &&
      "code" in error &&
      typeof error.code === "string"
        ? error.code
        : undefined;
    console.error("[http/error]", request.method, request.path, name, code ?? "");
    response.status(500).json({
      error: { code: "internal_error", message: "An unexpected server error occurred." },
    });
  };
  app.use(errors);
  return app;
};
