import { AuthError } from "../auth/errors.js";
import type { AccessRequestStatus, InstitutionAccessStore } from "./types.js";

const uuidPattern =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

const validId = (id: string, label: string): void => {
  if (!uuidPattern.test(id)) {
    throw new AuthError(400, "invalid_id", `${label} must be a UUID.`);
  }
};

const validPage = (page: number, pageSize: number): void => {
  if (!Number.isInteger(page) || page < 1 || page > 1_000_000) {
    throw new AuthError(
      400,
      "invalid_pagination",
      "page must be a positive integer.",
    );
  }
  if (!Number.isInteger(pageSize) || pageSize < 1 || pageSize > 100) {
    throw new AuthError(
      400,
      "invalid_pagination",
      "pageSize must be between 1 and 100.",
    );
  }
};

const uniqueConflict = (error: unknown): never => {
  if (
    typeof error === "object" &&
    error !== null &&
    "code" in error &&
    error.code === "23505"
  ) {
    throw new AuthError(
      409,
      "access_request_conflict",
      "A pending request or active assignment already exists for this institute.",
    );
  }
  throw error;
};

export class InstitutionAccessService {
  constructor(private readonly store: InstitutionAccessStore) {}

  listOwnRequests(contributorId: string) {
    return this.store.listRequestsForContributor(contributorId);
  }

  listOwnAssignments(contributorId: string) {
    return this.store.listAssignmentsForContributor(contributorId);
  }

  async submitRequest(contributorId: string, institutionId: unknown) {
    if (typeof institutionId !== "string") {
      throw new AuthError(
        400,
        "invalid_institution_id",
        "institutionId is required.",
      );
    }
    validId(institutionId, "institutionId");
    try {
      return await this.store.submitRequest(contributorId, institutionId);
    } catch (error) {
      return uniqueConflict(error);
    }
  }

  async listRequests(input: {
    status: unknown;
    search: unknown;
    page: number;
    pageSize: number;
  }) {
    const status = input.status ?? "pending";
    if (
      status !== "pending" &&
      status !== "approved" &&
      status !== "rejected"
    ) {
      throw new AuthError(
        400,
        "invalid_status",
        "status must be pending, approved, or rejected.",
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
    validPage(input.page, input.pageSize);
    return this.store.listRequests({
      status: status as AccessRequestStatus,
      search: search.trim(),
      page: input.page,
      pageSize: input.pageSize,
    });
  }

  async decideRequest(input: {
    requestId: string;
    reviewerId: string;
    decision: unknown;
    reviewNotes: unknown;
  }) {
    validId(input.requestId, "requestId");
    if (input.decision !== "approved" && input.decision !== "rejected") {
      throw new AuthError(
        400,
        "invalid_decision",
        "decision must be approved or rejected.",
      );
    }
    if (
      input.reviewNotes !== undefined &&
      input.reviewNotes !== null &&
      (typeof input.reviewNotes !== "string" || input.reviewNotes.length > 2000)
    ) {
      throw new AuthError(
        400,
        "invalid_review_notes",
        "reviewNotes must be 2,000 characters or fewer.",
      );
    }
    try {
      return await this.store.decideRequest({
        requestId: input.requestId,
        reviewerId: input.reviewerId,
        decision: input.decision,
        reviewNotes:
          typeof input.reviewNotes === "string"
            ? input.reviewNotes.trim() || null
            : null,
      });
    } catch (error) {
      return uniqueConflict(error);
    }
  }

  async listContributors(input: {
    search: unknown;
    page: number;
    pageSize: number;
  }) {
    const search = input.search ?? "";
    if (typeof search !== "string" || search.length > 100) {
      throw new AuthError(
        400,
        "invalid_search",
        "search must be 100 characters or fewer.",
      );
    }
    validPage(input.page, input.pageSize);
    return this.store.listContributors({
      search: search.trim(),
      page: input.page,
      pageSize: input.pageSize,
    });
  }

  async getContributor(id: string) {
    validId(id, "contributorId");
    const contributor = await this.store.getContributor(id);
    if (!contributor) {
      throw new AuthError(
        404,
        "contributor_not_found",
        "Contributor not found.",
      );
    }
    return contributor;
  }

  async revokeAssignment(assignmentId: string, reviewerId: string) {
    validId(assignmentId, "assignmentId");
    const assignment = await this.store.revokeAssignment({
      assignmentId,
      reviewerId,
    });
    if (!assignment) {
      throw new AuthError(
        404,
        "assignment_not_found",
        "Active assignment not found.",
      );
    }
    return assignment;
  }
}
