import { Router, type Request, type Response, type NextFunction } from "express";
import { AuthError } from "../auth/errors.js";
import { InstitutionService } from "./service.js";

const queryInteger = (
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
      `${name} must be an integer between 1 and ${maximum}.`,
    );
  }
  return Number(value);
};

const pathId = (request: Request): string => {
  const id = request.params.id;
  if (typeof id !== "string") {
    throw new AuthError(400, "invalid_institution_id", "Institute ID is required.");
  }
  return id;
};

const asyncRoute = (
  handler: (request: Request, response: Response) => Promise<void>,
) => (request: Request, response: Response, next: NextFunction): void => {
  void handler(request, response).catch(next);
};

export const createInstitutionRouter = (
  service: InstitutionService,
): Router => {
  const router = Router();

  router.get(
    "/institutions",
    asyncRoute(async (_request, response) => {
      response.setHeader("Cache-Control", "no-store");
      response.status(200).json(await service.listActive());
    }),
  );

  router.get(
    "/admin/institutions",
    asyncRoute(async (request, response) => {
      const search =
        typeof request.query.search === "string" ? request.query.search.trim() : "";
      if (request.query.search !== undefined && typeof request.query.search !== "string") {
        throw new AuthError(400, "invalid_search", "search must be a string.");
      }
      const page = queryInteger(request.query.page, 1, "page", 1_000_000);
      const pageSize = queryInteger(request.query.pageSize, 20, "pageSize", 100);
      response.setHeader("Cache-Control", "no-store");
      response.status(200).json(await service.list({ search, page, pageSize }));
    }),
  );

  router.get(
    "/admin/institutions/:id",
    asyncRoute(async (request, response) => {
      response.setHeader("Cache-Control", "no-store");
      response.status(200).json(await service.get(pathId(request)));
    }),
  );

  router.post(
    "/admin/institutions",
    asyncRoute(async (request, response) => {
      response.status(201).json(await service.create(request.body));
    }),
  );

  router.patch(
    "/admin/institutions/:id",
    asyncRoute(async (request, response) => {
      response.status(200).json(
        await service.update(pathId(request), request.body),
      );
    }),
  );

  router.patch(
    "/admin/institutions/:id/status",
    asyncRoute(async (request, response) => {
      response.status(200).json(
        await service.setActive(pathId(request), request.body?.isActive),
      );
    }),
  );

  return router;
};
