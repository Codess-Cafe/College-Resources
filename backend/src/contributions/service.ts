import { digest, driveId, drivePdf } from "./drive.js";
import { newId } from "../auth/token.js";
import { AuthError } from "../auth/errors.js";
import { MAX_PDF_BYTES } from "./private_storage.js";
import type {
  AcademicCatalog,
  ContributionRecord,
  ContributionStore,
  PrivateFileStorage,
  SubmissionInput,
  UploadRecord,
} from "./types.js";

export class ContributionService {
  constructor(
    private readonly store: ContributionStore,
    private readonly storage: PrivateFileStorage,
    private readonly catalog: AcademicCatalog,
  ) {}

  async createUpload(
    ownerId: string,
    input: {
      fileName: string;
      mimeType: string;
      sizeBytes: number;
      institutionId: string;
    },
  ): Promise<{ uploadId: string; uploadUrl: string; expiresAt: string }> {
    const fileName = input.fileName.trim();
    if (
      !fileName.toLowerCase().endsWith(".pdf") ||
      input.mimeType !== "application/pdf" ||
      !Number.isSafeInteger(input.sizeBytes) ||
      input.sizeBytes < 5 ||
      input.sizeBytes > MAX_PDF_BYTES ||
      !isUuid(input.institutionId)
    ) {
      throw new AuthError(400, "invalid_upload", "Choose a PDF up to 20 MiB.");
    }
    if (!(await this.store.hasActiveAssignment(ownerId, input.institutionId))) {
      throw new AuthError(
        403,
        "institution_access_required",
        "An active administrator-approved institution assignment is required.",
      );
    }
    const id = newId();
    const expiresAt = new Date(Date.now() + 10 * 60 * 1000);
    const upload: UploadRecord = {
      id,
      ownerId,
      institutionId: input.institutionId,
      fileName: fileName.slice(0, 255),
      mimeType: input.mimeType,
      sizeBytes: input.sizeBytes,
      storageId: newId(),
      status: "created",
      sha256: null,
      expiresAt,
    };
    await this.store.createUpload(upload);
    return {
      uploadId: id,
      uploadUrl: `/api/v1/uploads/${id}/content`,
      expiresAt: expiresAt.toISOString(),
    };
  }

  async uploadPdf(
    ownerId: string,
    uploadId: string,
    request: import("node:http").IncomingMessage,
  ): Promise<void> {
    const upload = await this.store.getUpload(uploadId, ownerId);
    if (
      !upload ||
      upload.status !== "created" ||
      upload.expiresAt.getTime() <= Date.now()
    ) {
      throw new AuthError(
        404,
        "upload_not_found",
        "Upload ticket is unavailable.",
      );
    }
    if (
      !(await this.store.hasActiveAssignment(ownerId, upload.institutionId))
    ) {
      throw new AuthError(
        403,
        "institution_access_revoked",
        "The institution assignment for this upload is no longer active.",
      );
    }
    let checksum: string;
    try {
      checksum = await this.storage.storePdf(
        upload.storageId,
        request,
        upload.sizeBytes,
      );
    } catch (error) {
      await this.store.failUpload(
        uploadId,
        ownerId,
        error instanceof Error ? error.message : "PDF processing failed.",
      );
      throw error;
    }
    try {
      await this.store.completeUpload(uploadId, ownerId, checksum);
    } catch (error) {
      await this.storage.delete(upload.storageId);
      if (isUniqueViolation(error)) {
        await this.store.failUpload(
          uploadId,
          ownerId,
          "Duplicate PDF checksum.",
        );
        throw new AuthError(
          409,
          "duplicate_upload",
          "This PDF has already been uploaded.",
        );
      }
      await this.store.failUpload(
        uploadId,
        ownerId,
        error instanceof Error ? error.message : "PDF processing failed.",
      );
      throw error;
    }
  }

  async submit(
    ownerId: string,
    input: SubmissionInput,
  ): Promise<ContributionRecord> {
    const title = input.title.trim();
    const rightsBasis = input.rightsBasis.trim();
    if (
      !title ||
      title.length > 200 ||
      !input.rightsDeclaration ||
      !rightsBasis ||
      rightsBasis.length > 2000 ||
      (input.uploadId === null
        ? !input.sourceUrl || !isUuid(input.institutionId ?? "")
        : !isUuid(input.uploadId))
    ) {
      throw new AuthError(
        400,
        "invalid_submission",
        "Check the contribution metadata and rights declaration.",
      );
    }
    if (
      input.type === "pyq" &&
      (!input.examDetails ||
        !Number.isInteger(input.examDetails.examYear) ||
        input.examDetails.examYear < 1900 ||
        input.examDetails.examYear > new Date().getUTCFullYear() ||
        !input.examDetails.examType.trim())
    ) {
      throw new AuthError(
        400,
        "invalid_exam_details",
        "Enter valid examination details.",
      );
    }
    if (input.type !== "pyq" && input.examDetails !== null) {
      throw new AuthError(
        400,
        "invalid_exam_details",
        "Examination details are only valid for PYQs.",
      );
    }
    const id = input.sourceUrl === null ? null : driveId(input.sourceUrl);
    const previous =
      input.uploadId &&
      (await this.store.getContributionByUpload(input.uploadId, ownerId));
    const upload = input.uploadId
      ? await this.store.getUpload(input.uploadId, ownerId)
      : null;
    const institution = input.uploadId
      ? upload?.institutionId
      : input.institutionId;
    if (input.uploadId && !upload)
      throw new AuthError(
        400,
        "upload_incomplete",
        "Upload a valid PDF before submitting.",
      );
    if (
      !institution ||
      !(await this.store.hasActiveAssignment(ownerId, institution))
    )
      throw new AuthError(
        403,
        "institution_access_revoked",
        "An active assignment is required.",
      );
    if (previous) return previous;
    if (
      upload &&
      (upload.status !== "uploaded" ||
        upload.expiresAt.getTime() <= Date.now() ||
        !upload.sha256)
    )
      throw new AuthError(
        400,
        "upload_incomplete",
        "Upload a valid PDF before submitting.",
      );
    const context = await this.catalog.resolveCourse(
      input.courseId,
      input.unitIds,
    );
    if (context.institutionId !== institution) {
      throw new AuthError(
        403,
        "institution_mismatch",
        "The selected course does not belong to the institution assigned to this upload.",
      );
    }
    const bytes = id ? await drivePdf(id) : null;
    const sha256 = bytes ? digest(bytes) : upload!.sha256!;
    if (upload && sha256 !== upload.sha256)
      throw new AuthError(
        400,
        "drive_mismatch",
        "The Drive PDF must match the upload.",
      );
    const submission = {
      id: newId(),
      resourceId: newId(),
      contributorId: ownerId,
      uploadId: input.uploadId,
      driveId: id,
      title,
      context,
      type: input.type,
      format: input.format,
      unitIds: input.unitIds,
      rightsDeclaration: input.rightsDeclaration,
      rightsBasis,
      sourceUrl: input.sourceUrl,
      examDetails: input.examDetails,
      submittedAt: new Date(),
      fileName: upload?.fileName ?? title + ".pdf",
      sizeBytes: upload?.sizeBytes ?? bytes!.length,
      sha256,
    };
    try {
      return await this.store.createContribution(submission);
    } catch (error) {
      if (isUniqueViolation(error) && !input.uploadId)
        throw new AuthError(
          409,
          "duplicate_document",
          "This document has already been submitted.",
        );
      if (!input.uploadId) throw error;
      const completed = await this.store.getContributionByUpload(
        input.uploadId,
        ownerId,
      );
      if (completed) return completed;
      throw error;
    }
  }

  listMine(ownerId: string): Promise<ContributionRecord[]> {
    return this.store.listMine(ownerId);
  }

  getMine(
    contributionId: string,
    ownerId: string,
  ): Promise<ContributionRecord | null> {
    return this.store.getMine(contributionId, ownerId);
  }

  async cleanupExpiredUploads(): Promise<void> {
    await this.storage.removeStaleTemporaryFiles();
    for (const upload of await this.store.listExpiredUploads()) {
      await this.storage.delete(upload.storageId);
      await this.store.deleteExpiredUpload(upload.id);
    }
  }
}

const isUuid = (value: string): boolean =>
  /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(
    value,
  );

const isUniqueViolation = (error: unknown): boolean =>
  typeof error === "object" &&
  error !== null &&
  "code" in error &&
  error.code === "23505";

export class UnavailableAcademicCatalog implements AcademicCatalog {
  async resolveCourse(): Promise<never> {
    throw new AuthError(
      503,
      "academic_catalog_unavailable",
      "Contribution submission is unavailable until the canonical academic catalogue is integrated.",
    );
  }
}
