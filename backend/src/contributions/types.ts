import type { IncomingMessage } from "node:http";

export type ContributionStatus = "pending" | "approved" | "rejected";
export type UploadStatus = "created" | "uploaded" | "submitted" | "failed";
export type ResourceType = "notes" | "pyq" | "lab";
export type ResourceFormat = "handwritten" | "typed" | "scanned";

export interface UploadRecord {
  id: string;
  ownerId: string;
  institutionId: string;
  fileName: string;
  mimeType: string;
  sizeBytes: number;
  storageId: string;
  status: UploadStatus;
  sha256: string | null;
  expiresAt: Date;
}

export interface AcademicContext {
  institutionId: string;
  programmeId: string;
  semester: number;
  courseId: string;
}

export interface ExamDetails {
  examYear: number;
  examType: string;
  isSolved: boolean;
}

export interface SubmissionInput {
  uploadId: string | null;
  institutionId?: string;
  title: string;
  courseId: string;
  type: ResourceType;
  format: ResourceFormat;
  unitIds: string[];
  rightsDeclaration: boolean;
  rightsBasis: string;
  sourceUrl: string | null;
  examDetails: ExamDetails | null;
}

export interface ContributionRecord {
  id: string;
  resourceId: string;
  contributorId: string;
  uploadId: string | null;
  driveId?: string | null;
  title: string;
  context: AcademicContext;
  type: ResourceType;
  format: ResourceFormat;
  unitIds: string[];
  rightsDeclaration: boolean;
  rightsBasis: string;
  sourceUrl: string | null;
  examDetails: ExamDetails | null;
  status: ContributionStatus;
  rejectionReason: string | null;
  reviewedBy: string | null;
  reviewedAt: Date | null;
  submittedAt: Date;
  fileName: string;
  sizeBytes: number;
  sha256: string;
  pointsAwarded: number;
}

export interface ContributionStore {
  hasActiveAssignment(
    contributorId: string,
    institutionId: string,
  ): Promise<boolean>;
  createUpload(upload: UploadRecord): Promise<void>;
  getUpload(uploadId: string, ownerId: string): Promise<UploadRecord | null>;
  completeUpload(
    uploadId: string,
    ownerId: string,
    sha256: string,
  ): Promise<void>;
  failUpload(uploadId: string, ownerId: string, reason: string): Promise<void>;
  createContribution(
    input: Omit<
      ContributionRecord,
      | "status"
      | "rejectionReason"
      | "reviewedBy"
      | "reviewedAt"
      | "pointsAwarded"
    >,
  ): Promise<ContributionRecord>;
  getContributionByUpload(
    uploadId: string,
    ownerId: string,
  ): Promise<ContributionRecord | null>;
  listMine(ownerId: string): Promise<ContributionRecord[]>;
  getMine(
    contributionId: string,
    ownerId: string,
  ): Promise<ContributionRecord | null>;
  listExpiredUploads(): Promise<UploadRecord[]>;
  deleteExpiredUpload(uploadId: string): Promise<void>;
}

export interface AcademicCatalog {
  resolveCourse(courseId: string, unitIds: string[]): Promise<AcademicContext>;
}

export interface PrivateFileStorage {
  storePdf(
    storageId: string,
    request: IncomingMessage,
    expectedSize: number,
  ): Promise<string>;
  delete(storageId: string): Promise<void>;
  removeStaleTemporaryFiles(): Promise<void>;
}
