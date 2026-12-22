import {
  Router,
  type Request,
  type Response,
  type NextFunction,
} from "express";
import type { AuthService } from "../auth/service.js";
import { AuthError } from "../auth/errors.js";
import { requireRole } from "../auth/admin_authorization.js";
import type { AuthUser } from "../auth/types.js";
import { ContributionService } from "./service.js";
import type {
  ContributionRecord,
  ExamDetails,
  ResourceFormat,
  ResourceType,
  SubmissionInput,
} from "./types.js";

const UUID_PATTERN =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const resourceTypes = new Set<ResourceType>(["notes", "pyq", "lab"]);
const resourceFormats = new Set<ResourceFormat>([
  "handwritten",
  "typed",
  "scanned",
]);

const ownerId = (response: Response): string =>
  (response.locals.authUser as AuthUser).id;

const asyncRoute =
  (handler: (request: Request, response: Response) => Promise<void>) =>
  (request: Request, response: Response, next: NextFunction): void => {
    void handler(request, response).catch(next);
  };

export const createContributionRouter = (
  auth: AuthService,
  service: ContributionService,
): Router => {
  const router = Router();
  const requireContributor = requireRole(auth, "contributor");
  const requireAdministrator = requireRole(auth, "admin");

  router.post(
    "/uploads",
    requireContributor,
    asyncRoute(async (request, response) => {
      const body = record(request.body);
      if (
        !body ||
        typeof body.fileName !== "string" ||
        typeof body.mimeType !== "string" ||
        typeof body.sizeBytes !== "number" ||
        typeof body.institutionId !== "string"
      ) {
        throw new AuthError(
          400,
          "invalid_upload",
          "Provide fileName, mimeType, sizeBytes and institutionId.",
        );
      }
      response.status(201).json(
        await service.createUpload(ownerId(response), {
          fileName: body.fileName,
          mimeType: body.mimeType,
          sizeBytes: body.sizeBytes,
          institutionId: body.institutionId,
        }),
      );
    }),
  );

  router.put(
    "/uploads/:uploadId/content",
    requireContributor,
    asyncRoute(async (request, response) => {
      if (
        request.header("content-type")?.split(";")[0].trim() !==
        "application/pdf"
      ) {
        throw new AuthError(
          400,
          "invalid_mime_type",
          "Upload the file as application/pdf.",
        );
      }
      const uploadId = singleParam(request.params.uploadId);
      if (!uploadId || !UUID_PATTERN.test(uploadId)) {
        throw new AuthError(
          404,
          "upload_not_found",
          "Upload ticket is unavailable.",
        );
      }
      await service.uploadPdf(ownerId(response), uploadId, request);
      response.status(204).end();
    }),
  );

  router.post(
    "/contributions",
    requireContributor,
    asyncRoute(async (request, response) => {
      const input = parseSubmission(request.body);
      const contribution = await service.submit(ownerId(response), input);
      response.status(202).json(toApiContribution(contribution));
    }),
  );

  router.get(
    "/me/contributions",
    requireContributor,
    asyncRoute(async (_request, response) => {
      response.setHeader("Cache-Control", "no-store");
      response
        .status(200)
        .json(
          (await service.listMine(ownerId(response))).map(toApiContribution),
        );
    }),
  );

  router.get(
    "/me/contributions/:contributionId",
    requireContributor,
    asyncRoute(async (request, response) => {
      const id = singleParam(request.params.contributionId);
      if (!id || !UUID_PATTERN.test(id)) {
        throw new AuthError(404, "not_found", "Contribution not found.");
      }
      const contribution = await service.getMine(id, ownerId(response));
      if (!contribution) {
        throw new AuthError(404, "not_found", "Contribution not found.");
      }
      response.setHeader("Cache-Control", "no-store");
      response.status(200).json(toApiContribution(contribution));
    }),
  );

  router.get(
    "/admin/contributions",
    requireAdministrator,
    (_request, _response, next) => next(moderationUnavailable()),
  );
  router.post(
    "/admin/contributions/:contributionId/reviews",
    requireAdministrator,
    (_request, _response, next) => next(moderationUnavailable()),
  );

  return router;
};

const parseSubmission = (value: unknown): SubmissionInput => {
  const body = record(value);
  if (
    !body ||
    (body.sourceType === "drive"
      ? body.uploadId != null ||
        typeof body.institutionId !== "string" ||
        !body.sourceUrl
      : typeof body.uploadId !== "string" ||
        (body.sourceType !== undefined && body.sourceType !== "upload")) ||
    typeof body.title !== "string" ||
    typeof body.courseId !== "string" ||
    typeof body.type !== "string" ||
    !resourceTypes.has(body.type as ResourceType) ||
    typeof body.format !== "string" ||
    !resourceFormats.has(body.format as ResourceFormat) ||
    typeof body.rightsDeclaration !== "boolean" ||
    typeof body.rightsBasis !== "string" ||
    (body.unitIds !== undefined &&
      (!Array.isArray(body.unitIds) ||
        !body.unitIds.every(
          (unit): unit is string => typeof unit === "string",
        ))) ||
    (body.sourceUrl !== undefined && typeof body.sourceUrl !== "string")
  ) {
    throw new AuthError(
      400,
      "invalid_submission",
      "The contribution request is invalid.",
    );
  }
  let examDetails: ExamDetails | null = null;
  if (body.examDetails !== undefined && body.examDetails !== null) {
    const exam = record(body.examDetails);
    if (
      !exam ||
      typeof exam.examYear !== "number" ||
      typeof exam.examType !== "string" ||
      typeof exam.isSolved !== "boolean"
    ) {
      throw new AuthError(
        400,
        "invalid_exam_details",
        "Examination details are invalid.",
      );
    }
    examDetails = {
      examYear: exam.examYear,
      examType: exam.examType,
      isSolved: exam.isSolved,
    };
  }
  return {
    uploadId: typeof body.uploadId === "string" ? body.uploadId : null,
    institutionId: body.institutionId as string,
    title: body.title,
    courseId: body.courseId,
    type: body.type as ResourceType,
    format: body.format as ResourceFormat,
    unitIds: (body.unitIds as string[] | undefined) ?? [],
    rightsDeclaration: body.rightsDeclaration,
    rightsBasis: body.rightsBasis,
    sourceUrl: (body.sourceUrl as string | undefined) ?? null,
    examDetails,
  };
};

export const toApiContribution = (entry: ContributionRecord) => ({
  id: entry.id,
  resourceId: entry.resourceId,
  uploadId: entry.uploadId,
  sourceType: entry.uploadId ? "upload" : "drive",
  driveId: entry.driveId,
  title: entry.title,
  institutionId: entry.context.institutionId,
  programmeId: entry.context.programmeId,
  semester: entry.context.semester,
  courseId: entry.context.courseId,
  type: entry.type,
  format: entry.format,
  unitIds: entry.unitIds,
  rightsDeclaration: entry.rightsDeclaration,
  rightsBasis: entry.rightsBasis,
  sourceUrl: entry.sourceUrl,
  examDetails: entry.examDetails,
  status: entry.status,
  reviewNotes: entry.rejectionReason,
  rejectionReason: entry.rejectionReason,
  reviewedBy: entry.reviewedBy,
  reviewedAt: entry.reviewedAt?.toISOString() ?? null,
  submittedAt: entry.submittedAt.toISOString(),
  fileName: entry.fileName,
  sizeBytes: entry.sizeBytes,
  pointsAwarded: entry.pointsAwarded,
});

const moderationUnavailable = (): AuthError =>
  new AuthError(
    501,
    "publication_backend_unavailable",
    "Contribution moderation is unavailable until resource publication and points services are integrated.",
  );

const record = (value: unknown): Record<string, unknown> | null =>
  typeof value === "object" && value !== null && !Array.isArray(value)
    ? (value as Record<string, unknown>)
    : null;

const singleParam = (value: string | string[] | undefined): string | null =>
  typeof value === "string" ? value : null;
