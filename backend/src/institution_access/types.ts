import type { Institution } from "../institutions/types.js";

export type AccessRequestStatus = "pending" | "approved" | "rejected";
export type AssignmentStatus = "active" | "revoked";

export interface AccessRequest {
  id: string;
  contributorId: string;
  contributorName: string;
  contributorEmail: string;
  institution: Pick<Institution, "id" | "name" | "shortName" | "slug">;
  status: AccessRequestStatus;
  requestedAt: string;
  reviewNotes: string | null;
  reviewedBy: string | null;
  reviewedAt: string | null;
}

export interface ContributorAssignment {
  id: string;
  contributorId: string;
  institution: Pick<Institution, "id" | "name" | "shortName" | "slug">;
  accessRequestId: string;
  status: AssignmentStatus;
  assignedBy: string;
  assignedAt: string;
  revokedBy: string | null;
  revokedAt: string | null;
}

export interface ContributorSummary {
  id: string;
  email: string;
  displayName: string;
  avatarUrl: string | null;
  createdAt: string;
  assignments: ContributorAssignment[];
}

export interface ContributorPage {
  items: ContributorSummary[];
  total: number;
  page: number;
  pageSize: number;
}

export interface InstitutionAccessStore {
  listRequestsForContributor(contributorId: string): Promise<AccessRequest[]>;
  listAssignmentsForContributor(
    contributorId: string,
  ): Promise<ContributorAssignment[]>;
  submitRequest(
    contributorId: string,
    institutionId: string,
  ): Promise<AccessRequest>;
  listRequests(input: {
    status: AccessRequestStatus;
    search: string;
    page: number;
    pageSize: number;
  }): Promise<{
    items: AccessRequest[];
    total: number;
    page: number;
    pageSize: number;
  }>;
  decideRequest(input: {
    requestId: string;
    reviewerId: string;
    decision: Exclude<AccessRequestStatus, "pending">;
    reviewNotes: string | null;
  }): Promise<{
    request: AccessRequest;
    assignment: ContributorAssignment | null;
  }>;
  listContributors(input: {
    search: string;
    page: number;
    pageSize: number;
  }): Promise<ContributorPage>;
  getContributor(id: string): Promise<ContributorSummary | null>;
  revokeAssignment(input: {
    assignmentId: string;
    reviewerId: string;
  }): Promise<ContributorAssignment | null>;
}
