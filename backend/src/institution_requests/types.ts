import type { Institution, InstitutionFields } from "../institutions/types.js";

export type InstitutionRequestStatus =
  | "pending"
  | "in_review"
  | "added"
  | "rejected"
  | "duplicate";

export type InstitutionRequestReviewStatus = Exclude<
  InstitutionRequestStatus,
  "pending"
>;

export interface LinkedInstitutionSummary {
  id: string;
  name: string;
  shortName: string;
  slug: string;
  isActive: boolean;
}

export interface InstitutionRequest {
  id: string;
  studentUserId: string;
  studentName: string;
  studentEmail: string;
  collegeName: string;
  branchName: string;
  semester: number;
  subjectName: string | null;
  status: InstitutionRequestStatus;
  reviewNotes: string | null;
  linkedInstitutionId: string | null;
  linkedInstitution: LinkedInstitutionSummary | null;
  duplicateOfRequestId: string | null;
  reviewedBy: string | null;
  reviewerName: string | null;
  reviewedAt: string | null;
  createdAt: string;
  updatedAt: string;
}

export interface InstitutionRequestList {
  items: InstitutionRequest[];
  total: number;
  page: number;
  pageSize: number;
}

export interface CreateInstitutionRequestInput {
  studentUserId: string;
  studentName: string;
  studentEmail: string;
  collegeName: string;
  branchName: string;
  semester: number;
  subjectName: string | null;
}

export interface ReviewInstitutionRequestInput {
  requestId: string;
  reviewerId: string;
  status: InstitutionRequestReviewStatus;
  reviewNotes: string | null;
  linkedInstitutionId: string | null;
  duplicateOfRequestId: string | null;
  newInstitution?: Required<InstitutionFields> | null;
}

export interface InstitutionRequestStore {
  create(input: CreateInstitutionRequestInput): Promise<InstitutionRequest>;
  list(input: {
    status: InstitutionRequestStatus | "all";
    search: string;
    page: number;
    pageSize: number;
  }): Promise<InstitutionRequestList>;
  get(id: string): Promise<InstitutionRequest | null>;
  review(input: ReviewInstitutionRequestInput): Promise<{
    request: InstitutionRequest;
    createdInstitution?: Institution;
  }>;
}
