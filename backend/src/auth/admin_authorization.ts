import type { RequestHandler } from "express";
import { AuthError, invalidSession } from "./errors.js";
import { AuthService } from "./service.js";
import type { UserRole } from "./types.js";

const bearerToken = (
  request: Parameters<RequestHandler>[0],
): string | undefined => {
  const authorization = request.header("authorization");
  if (!authorization?.startsWith("Bearer ")) return undefined;
  return authorization.slice("Bearer ".length).trim();
};

export const requireRole =
  (service: AuthService, role: UserRole): RequestHandler =>
  async (request, response, next) => {
    try {
      const token = bearerToken(request);
      if (!token) throw invalidSession();
      const user = await service.authenticateAccessToken(token);
      if (user.role !== role) {
        const roleName =
          role === "admin"
            ? "Administrator"
            : role === "contributor"
              ? "Contributor"
              : "Student";
        throw new AuthError(
          403,
          `${role}_required`,
          `${roleName} access is required.`,
        );
      }
      response.locals.authUser = user;
      next();
    } catch (error) {
      next(error);
    }
  };

export const requireAdmin = (service: AuthService): RequestHandler =>
  requireRole(service, "admin");

export const requireContributor = (service: AuthService): RequestHandler =>
  requireRole(service, "contributor");

export const requireStudent = (service: AuthService): RequestHandler =>
  requireRole(service, "user");
