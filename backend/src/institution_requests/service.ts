import { AuthError } from "../auth/errors.js";
import type { AuthUser } from "../auth/types.js";
import { validateInstitutionCreateInput } from "../institutions/service.js";
import type { InstitutionFields } from "../institutions/types.js";
import type {
  InstitutionRequestReviewStatus,
  InstitutionRequestStatus,
  InstitutionRequestStore,
} from "./types.js";

const uuidPattern =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

const validStatuses = new Set<InstitutionRequestStatus>([
  "pending",
  "in_review",
  "added",
  "rejected",
  "duplicate",
]);

const validReviewStatuses = new Set<InstitutionRequestReviewStatus>([
  "in_review",
  "added",
  "rejected",
  "duplicate",
]);

const normalizeText = (value: string): string =>
  value.trim().replace(/\s+/g, " ");

const requiredText = (
  value: unknown,
  label: string,
  minLength: number,
  maxLength: number,
): string => {
  if (typeof value !== "string") {
    throw new AuthError(400, "invalid_request", `${label} is required.`);
  }
  const normalized = normalizeText(value);
  if (normalized.length < minLength || normalized.length > maxLength) {
    throw new AuthError(
      400,
      "invalid_request",
      `${label} must be between ${minLength} and ${maxLength} characters.`,
    );
  }
  return normalized;
};

const optionalSubject = (value: unknown): string | null => {
  if (value === undefined || value === null) return null;
  if (typeof value !== "string") {
    throw new AuthError(
      400,
      "invalid_request",
      "Subject name must be a string.",
    );
  }
  const normalized = normalizeText(value);
  if (normalized.length === 0) return null;
  if (normalized.length < 2 || normalized.length > 120) {
    throw new AuthError(
      400,
      "invalid_request",
      "Subject name must be between 2 and 120 characters.",
    );
  }
  return normalized;
};

const optionalNotes = (value: unknown): string | null => {
  if (value === undefined || value === null) return null;
  if (typeof value !== "string" || value.length > 2000) {
    throw new AuthError(
      400,
      "invalid_review_notes",
      "reviewNotes must be 2,000 characters or fewer.",
    );
  }
  return value.trim() || null;
};

const validId = (id: string, label: string): void => {
  if (!uuidPattern.test(id)) {
    throw new AuthError(400, "invalid_id", `${label} must be a UUID.`);
  }
};

const mapPgError = (error: unknown): never => {
  if (error instanceof AuthError) throw error;
  if (typeof error === "object" && error !== null && "code" in error) {
    if (error.code === "23505") {
      throw new AuthError(
        409,
        "institution_request_conflict",
        "A conflicting active request or institution slug already exists.",
      );
    }
  }
  throw error;
};

export class InstitutionRequestService {
  constructor(private readonly store: InstitutionRequestStore) {}

  async submit(student: AuthUser, input: unknown) {
    if (student.role !== "user") {
      throw new AuthError(
        403,
        "student_required",
        "Only authenticated students can submit institution requests.",
      );
    }
    if (typeof input !== "object" || input === null || Array.isArray(input)) {
      throw new AuthError(
        400,
        "invalid_request",
        "A JSON object is required.",
      );
    }
    const body = input as Record<string, unknown>;
    const collegeName = requiredText(body.collegeName, "College name", 2, 100);
    const branchName = requiredText(
      body.branchName,
      "Department / branch",
      2,
      100,
    );
    const semester = body.semester;
    if (
      typeof semester !== "number" ||
      !Number.isInteger(semester) ||
      semester < 1 ||
      semester > 8
    ) {
      throw new AuthError(
        400,
        "invalid_request",
        "Semester must be an integer between 1 and 8.",
      );
    }
    const subjectName = optionalSubject(body.subjectName);

    // Strictly derive student identity from the authenticated session record.
    // Any studentUserId / studentName / studentEmail in body is ignored.
    try {
      return await this.store.create({
        studentUserId: student.id,
        studentName: student.displayName,
        studentEmail: student.email,
        collegeName,
        branchName,
        semester,
        subjectName,
      });
    } catch (error) {
      return mapPgError(error);
    }
  }

  async list(input: {
    status: unknown;
    search: unknown;
    page: number;
    pageSize: number;
  }) {
    const rawStatus = input.status ?? "all";
    if (
      rawStatus !== "all" &&
      (typeof rawStatus !== "string" ||
        !validStatuses.has(rawStatus as InstitutionRequestStatus))
    ) {
      throw new AuthError(
        400,
        "invalid_status",
        "status must be all, pending, in_review, added, rejected, or duplicate.",
      );
    }
    const search = input.search ?? "";
    if (typeof search !== "string" || search.length > 100) {
      throw new AuthError(
        400,
        "invalid_search",
        "search must be 100 characters or fewer.",
      );
    }
    if (!Number.isInteger(input.page) || input.page < 1 || input.page > 1_000_000) {
      throw new AuthError(
        400,
        "invalid_pagination",
        "page must be a positive integer.",
      );
    }
    if (!Number.isInteger(input.pageSize) || input.pageSize < 1 || input.pageSize > 100) {
      throw new AuthError(
        400,
        "invalid_pagination",
        "pageSize must be between 1 and 100.",
      );
    }
    return this.store.list({
      status: rawStatus as InstitutionRequestStatus | "all",
      search: search.trim(),
      page: input.page,
      pageSize: input.pageSize,
    });
  }

  async get(id: string) {
    validId(id, "requestId");
    const request = await this.store.get(id);
    if (!request) {
      throw new AuthError(
        404,
        "institution_request_not_found",
        "Institution request not found.",
      );
    }
    return request;
  }

  async review(input: { requestId: string; reviewerId: string; body: unknown }) {
    validId(input.requestId, "requestId");
    if (
      typeof input.body !== "object" ||
      input.body === null ||
      Array.isArray(input.body)
    ) {
      throw new AuthError(
        400,
        "invalid_request",
        "A JSON object is required.",
      );
    }
    const body = input.body as Record<string, unknown>;
    const status = body.status;
    if (
      typeof status !== "string" ||
      !validReviewStatuses.has(status as InstitutionRequestReviewStatus)
    ) {
      throw new AuthError(
        400,
        "invalid_status",
        "status must be in_review, added, rejected, or duplicate.",
      );
    }
    const reviewNotes = optionalNotes(body.reviewNotes);

    let linkedInstitutionId: string | null = null;
    let newInstitution: Required<InstitutionFields> | null = null;

    if (status === "added") {
      const hasLinked =
        body.linkedInstitutionId !== undefined &&
        body.linkedInstitutionId !== null;
      const hasNew =
        body.newInstitution !== undefined && body.newInstitution !== null;
      if (hasLinked === hasNew) {
        throw new AuthError(
          400,
          "linked_institution_required",
          "Provide either linkedInstitutionId or newInstitution when marking as added.",
        );
      }
      if (hasLinked) {
        if (typeof body.linkedInstitutionId !== "string") {
          throw new AuthError(
            400,
            "invalid_institution_id",
            "linkedInstitutionId must be a UUID.",
          );
        }
        validId(body.linkedInstitutionId, "linkedInstitutionId");
        linkedInstitutionId = body.linkedInstitutionId;
      } else {
        newInstitution = validateInstitutionCreateInput(body.newInstitution);
      }
    }

    let duplicateOfRequestId: string | null = null;
    if (
      status === "duplicate" &&
      body.duplicateOfRequestId !== undefined &&
      body.duplicateOfRequestId !== null &&
      body.duplicateOfRequestId !== ""
    ) {
      if (typeof body.duplicateOfRequestId !== "string") {
        throw new AuthError(
          400,
          "invalid_duplicate_reference",
          "duplicateOfRequestId must be a UUID.",
        );
      }
      validId(body.duplicateOfRequestId, "duplicateOfRequestId");
      if (body.duplicateOfRequestId === input.requestId) {
        throw new AuthError(
          400,
          "invalid_duplicate_reference",
          "A request cannot be marked as a duplicate of itself.",
        );
      }
      duplicateOfRequestId = body.duplicateOfRequestId;
    }

    try {
      return await this.store.review({
        requestId: input.requestId,
        reviewerId: input.reviewerId,
        status: status as InstitutionRequestReviewStatus,
        reviewNotes,
        linkedInstitutionId,
        duplicateOfRequestId,
        newInstitution,
      });
    } catch (error) {
      return mapPgError(error);
    }
  }
}
