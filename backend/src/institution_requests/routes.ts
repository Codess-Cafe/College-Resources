import {
  Router,
  type NextFunction,
  type Request,
  type Response,
} from "express";
import { requireStudent } from "../auth/admin_authorization.js";
import { AuthError } from "../auth/errors.js";
import type { AuthService } from "../auth/service.js";
import type { AuthUser } from "../auth/types.js";
import { InstitutionRequestService } from "./service.js";

const asyncRoute =
  (handler: (request: Request, response: Response) => Promise<void>) =>
  (request: Request, response: Response, next: NextFunction): void => {
    void handler(request, response).catch(next);
  };

const pageNumber = (
  value: unknown,
  fallback: number,
  name: string,
  maximum: number,
): number => {
  if (value === undefined) return fallback;
  if (
    typeof value !== "string" ||
    !/^[1-9]\d*$/.test(value) ||
    Number(value) > maximum
  ) {
    throw new AuthError(
      400,
      "invalid_pagination",
      `${name} must be a positive integer no greater than ${maximum}.`,
    );
  }
  return Number(value);
};

const currentUser = (response: Response): AuthUser => {
  const user = response.locals.authUser as AuthUser | undefined;
  if (!user) {
    throw new AuthError(401, "invalid_session", "A valid session is required.");
  }
  return user;
};

const pathId = (request: Request): string => {
  const id = request.params.id;
  if (typeof id !== "string") {
    throw new AuthError(400, "invalid_id", "requestId is required.");
  }
  return id;
};

export const createInstitutionRequestRouter = (
  auth: AuthService,
  service: InstitutionRequestService,
): Router => {
  const router = Router();
  const studentOnly = requireStudent(auth);

  // Student-only submission endpoint. Admin endpoints are protected by the
  // application-level /api/v1/admin requireAdmin middleware.
  router.post(
    "/institution-requests",
    studentOnly,
    asyncRoute(async (request, response) => {
      const user = currentUser(response);
      response.setHeader("Cache-Control", "no-store");
      response.status(201).json(await service.submit(user, request.body));
    }),
  );

  router.get(
    "/admin/institution-requests",
    asyncRoute(async (request, response) => {
      const search = request.query.search;
      if (search !== undefined && typeof search !== "string") {
        throw new AuthError(400, "invalid_search", "search must be a string.");
      }
      const status = request.query.status;
      if (status !== undefined && typeof status !== "string") {
        throw new AuthError(400, "invalid_status", "status must be a string.");
      }
      response.setHeader("Cache-Control", "no-store");
      response.status(200).json(
        await service.list({
          status,
          search,
          page: pageNumber(request.query.page, 1, "page", 1_000_000),
          pageSize: pageNumber(request.query.pageSize, 20, "pageSize", 100),
        }),
      );
    }),
  );

  router.get(
    "/admin/institution-requests/:id",
    asyncRoute(async (request, response) => {
      response.setHeader("Cache-Control", "no-store");
      response.status(200).json(await service.get(pathId(request)));
    }),
  );

  router.patch(
    "/admin/institution-requests/:id",
    asyncRoute(async (request, response) => {
      const user = currentUser(response);
      response.setHeader("Cache-Control", "no-store");
      response.status(200).json(
        await service.review({
          requestId: pathId(request),
          reviewerId: user.id,
          body: request.body,
        }),
      );
    }),
  );

  return router;
};
