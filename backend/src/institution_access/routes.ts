import {
  Router,
  type Request,
  type Response,
  type NextFunction,
} from "express";
import { AuthError } from "../auth/errors.js";
import type { AuthUser } from "../auth/types.js";
import { InstitutionAccessService } from "./service.js";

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
  if (!user)
    throw new AuthError(401, "invalid_session", "A valid session is required.");
  return user;
};

const pathId = (request: Request, name: string): string => {
  const id = request.params.id;
  if (typeof id !== "string") {
    throw new AuthError(400, "invalid_id", `${name} is required.`);
  }
  return id;
};

export const createInstitutionAccessRouter = (
  service: InstitutionAccessService,
): Router => {
  const router = Router();

  router.get(
    "/contributor/institution-access/requests",
    asyncRoute(async (_request, response) => {
      response.setHeader("Cache-Control", "no-store");
      response
        .status(200)
        .json(await service.listOwnRequests(currentUser(response).id));
    }),
  );
  router.get(
    "/contributor/institution-access/assignments",
    asyncRoute(async (_request, response) => {
      response.setHeader("Cache-Control", "no-store");
      response
        .status(200)
        .json(await service.listOwnAssignments(currentUser(response).id));
    }),
  );
  router.post(
    "/contributor/institution-access/requests",
    asyncRoute(async (request, response) => {
      const user = currentUser(response);
      response
        .status(201)
        .json(
          await service.submitRequest(user.id, request.body?.institutionId),
        );
    }),
  );

  router.get(
    "/admin/institution-access/requests",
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
        await service.listRequests({
          status,
          search,
          page: pageNumber(request.query.page, 1, "page", 1_000_000),
          pageSize: pageNumber(request.query.pageSize, 20, "pageSize", 100),
        }),
      );
    }),
  );
  router.post(
    "/admin/institution-access/requests/:id/decision",
    asyncRoute(async (request, response) => {
      const user = currentUser(response);
      response.status(200).json(
        await service.decideRequest({
          requestId: pathId(request, "requestId"),
          reviewerId: user.id,
          decision: request.body?.decision,
          reviewNotes: request.body?.reviewNotes,
        }),
      );
    }),
  );
  router.get(
    "/admin/contributors",
    asyncRoute(async (request, response) => {
      const search = request.query.search;
      if (search !== undefined && typeof search !== "string") {
        throw new AuthError(400, "invalid_search", "search must be a string.");
      }
      response.setHeader("Cache-Control", "no-store");
      response.status(200).json(
        await service.listContributors({
          search,
          page: pageNumber(request.query.page, 1, "page", 1_000_000),
          pageSize: pageNumber(request.query.pageSize, 20, "pageSize", 100),
        }),
      );
    }),
  );
  router.get(
    "/admin/contributors/:id",
    asyncRoute(async (request, response) => {
      response.setHeader("Cache-Control", "no-store");
      response
        .status(200)
        .json(await service.getContributor(pathId(request, "contributorId")));
    }),
  );
  router.post(
    "/admin/contributor-institution-assignments/:id/revoke",
    asyncRoute(async (request, response) => {
      const user = currentUser(response);
      response
        .status(200)
        .json(
          await service.revokeAssignment(
            pathId(request, "assignmentId"),
            user.id,
          ),
        );
    }),
  );

  return router;
};
