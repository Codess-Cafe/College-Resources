import { AuthError } from "../auth/errors.js";
import type { Pool } from "pg";
import type {
  ContributionRecord,
  ContributionStore,
  ResourceFormat,
  ResourceType,
  UploadRecord,
  UploadStatus,
} from "./types.js";

interface UploadRow {
  id: string;
  contributor_id: string;
  institution_id: string;
  file_name: string;
  mime_type: string;
  size_bytes: string;
  storage_id: string;
  status: UploadStatus;
  sha256: string | null;
  expires_at: Date;
}

export interface ContributionRow {
  id: string;
  resource_id: string;
  contributor_id: string;
  upload_id: string | null;
  drive_id: string | null;
  title: string;
  institution_id: string;
  programme_id: string;
  semester: number;
  course_id: string;
  type: ResourceType;
  format: ResourceFormat;
  unit_ids: string[];
  rights_declaration: boolean;
  rights_basis: string;
  source_url: string | null;
  exam_year: number | null;
  exam_type: string | null;
  is_solved: boolean | null;
  status: ContributionRecord["status"];
  rejection_reason: string | null;
  reviewed_by: string | null;
  reviewed_at: Date | null;
  submitted_at: Date;
  file_name: string;
  size_bytes: string;
  sha256: string;
  points_awarded: number;
}

const mapUpload = (row: UploadRow): UploadRecord => ({
  id: row.id,
  ownerId: row.contributor_id,
  institutionId: row.institution_id,
  fileName: row.file_name,
  mimeType: row.mime_type,
  sizeBytes: Number(row.size_bytes),
  storageId: row.storage_id,
  status: row.status,
  sha256: row.sha256,
  expiresAt: row.expires_at,
});

export const mapContribution = (row: ContributionRow): ContributionRecord => ({
  id: row.id,
  resourceId: row.resource_id,
  contributorId: row.contributor_id,
  uploadId: row.upload_id,
  driveId: row.drive_id,
  title: row.title,
  context: {
    institutionId: row.institution_id,
    programmeId: row.programme_id,
    semester: row.semester,
    courseId: row.course_id,
  },
  type: row.type,
  format: row.format,
  unitIds: row.unit_ids,
  rightsDeclaration: row.rights_declaration,
  rightsBasis: row.rights_basis,
  sourceUrl: row.source_url,
  examDetails:
    row.exam_year === null || row.exam_type === null || row.is_solved === null
      ? null
      : {
          examYear: row.exam_year,
          examType: row.exam_type,
          isSolved: row.is_solved,
        },
  status: row.status,
  rejectionReason: row.rejection_reason,
  reviewedBy: row.reviewed_by,
  reviewedAt: row.reviewed_at,
  submittedAt: row.submitted_at,
  fileName: row.file_name,
  sizeBytes: Number(row.size_bytes),
  sha256: row.sha256,
  pointsAwarded: row.points_awarded,
});

export const contributionColumns = `
  c.id, c.resource_id, c.contributor_id, c.upload_id, c.drive_id, c.title,
  c.institution_id, c.programme_id, c.semester, c.course_id, c.type,
  c.format, c.unit_ids, c.rights_declaration, c.rights_basis,
  c.source_url, c.exam_year, c.exam_type, c.is_solved, c.status,
  c.rejection_reason, c.reviewed_by, c.reviewed_at, c.submitted_at,
  f.file_name, f.size_bytes, f.sha256, c.points_awarded
`;

export class PostgresContributionStore implements ContributionStore {
  constructor(private readonly pool: Pool) {}

  async hasActiveAssignment(
    contributorId: string,
    institutionId: string,
  ): Promise<boolean> {
    const result = await this.pool.query(
      `SELECT 1
       FROM contributor_institution_assignments
       WHERE contributor_id = $1 AND institution_id = $2 AND status = 'active' AND EXISTS (SELECT FROM institutions WHERE id=$2 AND is_active)`,
      [contributorId, institutionId],
    );
    return result.rowCount === 1;
  }

  async createUpload(upload: UploadRecord): Promise<void> {
    const result = await this.pool.query(
      `INSERT INTO contribution_uploads
         (id, contributor_id, institution_id, file_name, mime_type, size_bytes,
          storage_id, status, expires_at)
       VALUES ($1, $2, $3, $4, $5, $6, $7, 'created', $8)`,
      [
        upload.id,
        upload.ownerId,
        upload.institutionId,
        upload.fileName,
        upload.mimeType,
        upload.sizeBytes,
        upload.storageId,
        upload.expiresAt,
      ],
    );
    if (result.rowCount !== 1) {
      throw new Error("Could not create contribution upload ticket.");
    }
  }

  async getUpload(
    uploadId: string,
    ownerId: string,
  ): Promise<UploadRecord | null> {
    const result = await this.pool.query<UploadRow>(
      `SELECT id, contributor_id, institution_id, file_name, mime_type, size_bytes,
              storage_id, status, sha256, expires_at
       FROM contribution_uploads
       WHERE id = $1 AND contributor_id = $2`,
      [uploadId, ownerId],
    );
    return result.rows[0] && result.rows[0].institution_id
      ? mapUpload(result.rows[0])
      : null;
  }

  async completeUpload(
    uploadId: string,
    ownerId: string,
    sha256: string,
  ): Promise<void> {
    const result = await this.pool.query(
      `UPDATE contribution_uploads
       SET status = 'uploaded', sha256 = $3, uploaded_at = now(), updated_at = now()
       WHERE id = $1 AND contributor_id = $2 AND status = 'created'
         AND expires_at > now()`,
      [uploadId, ownerId, sha256],
    );
    if (result.rowCount !== 1) {
      throw new Error("Upload ticket changed before completion.");
    }
  }

  async failUpload(
    uploadId: string,
    ownerId: string,
    reason: string,
  ): Promise<void> {
    await this.pool.query(
      `UPDATE contribution_uploads
       SET status = 'failed', failure_reason = $3, updated_at = now()
       WHERE id = $1 AND contributor_id = $2 AND status = 'created'`,
      [uploadId, ownerId, reason.slice(0, 500)],
    );
  }

  async createContribution(
    input: Omit<
      ContributionRecord,
      | "status"
      | "rejectionReason"
      | "reviewedBy"
      | "reviewedAt"
      | "pointsAwarded"
    >,
  ): Promise<ContributionRecord> {
    const client = await this.pool.connect();
    try {
      await client.query("BEGIN");
      const assignment = await client.query(
        `SELECT id
         FROM contributor_institution_assignments
         WHERE contributor_id = $1 AND institution_id = $2 AND status = 'active' AND EXISTS (SELECT FROM institutions WHERE id=$2 AND is_active)
         FOR SHARE`,
        [input.contributorId, input.context.institutionId],
      );
      if (assignment.rowCount !== 1) {
        throw new AuthError(
          403,
          "institution_access_revoked",
          "An active institution assignment is required to submit.",
        );
      }
      if (input.uploadId) {
        const claimed = await client.query(
          `UPDATE contribution_uploads
         SET status = 'submitted', updated_at = now()
         WHERE id = $1 AND contributor_id = $2 AND status = 'uploaded' AND institution_id = $3
           AND expires_at > now()
         RETURNING id`,
          [input.uploadId, input.contributorId, input.context.institutionId],
        );
        if (claimed.rowCount !== 1) {
          throw new Error(
            "The uploaded file is no longer available for submission.",
          );
        }
      }
      await client.query(
        `INSERT INTO contributions
           (id, resource_id, contributor_id, upload_id, title, institution_id,
            programme_id, semester, course_id, type, format, unit_ids,
            rights_declaration, rights_basis, source_url, exam_year, exam_type,
            is_solved, status, submitted_at,source_type,drive_id)
         VALUES
           ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12,
            $13, $14, $15, $16, $17, $18, 'pending', $19,$20,$21)`,
        [
          input.id,
          input.resourceId,
          input.contributorId,
          input.uploadId,
          input.title,
          input.context.institutionId,
          input.context.programmeId,
          input.context.semester,
          input.context.courseId,
          input.type,
          input.format,
          input.unitIds,
          input.rightsDeclaration,
          input.rightsBasis,
          input.sourceUrl,
          input.examDetails?.examYear ?? null,
          input.examDetails?.examType ?? null,
          input.examDetails?.isSolved ?? null,
          input.submittedAt,
          input.uploadId ? "upload" : "drive",
          input.driveId,
        ],
      );
      if (!input.uploadId)
        await client.query(
          `INSERT INTO contribution_files(id,contribution_id,file_name,mime_type,size_bytes,sha256,validation_status)
         VALUES(gen_random_uuid(),$1,$2,'application/pdf',$3,$4,'validated')`,
          [input.id, input.fileName, input.sizeBytes, input.sha256],
        );
      else
        await client.query(
          `INSERT INTO contribution_files
           (id, contribution_id, upload_id, storage_id, file_name,
            mime_type, size_bytes, sha256, validation_status)
         SELECT gen_random_uuid(), $1, u.id, u.storage_id, u.file_name,
                u.mime_type, u.size_bytes, u.sha256, 'validated'
         FROM contribution_uploads u
         WHERE u.id = $2`,
          [input.id, input.uploadId],
        );
      const result = await client.query<ContributionRow>(
        `SELECT ${contributionColumns}
         FROM contributions c
         JOIN contribution_files f ON f.contribution_id = c.id
         WHERE c.id = $1`,
        [input.id],
      );
      await client.query("COMMIT");
      return mapContribution(result.rows[0]);
    } catch (error) {
      await client.query("ROLLBACK");
      throw error;
    } finally {
      client.release();
    }
  }

  async listMine(ownerId: string): Promise<ContributionRecord[]> {
    const result = await this.pool.query<ContributionRow>(
      `SELECT ${contributionColumns}
       FROM contributions c
       JOIN contribution_files f ON f.contribution_id = c.id
       WHERE c.contributor_id = $1
       ORDER BY c.submitted_at DESC, c.id DESC`,
      [ownerId],
    );
    return result.rows.map(mapContribution);
  }

  async getMine(
    contributionId: string,
    ownerId: string,
  ): Promise<ContributionRecord | null> {
    const result = await this.pool.query<ContributionRow>(
      `SELECT ${contributionColumns}
       FROM contributions c
       JOIN contribution_files f ON f.contribution_id = c.id
       WHERE c.id = $1 AND c.contributor_id = $2`,
      [contributionId, ownerId],
    );
    return result.rows[0] ? mapContribution(result.rows[0]) : null;
  }

  async getContributionByUpload(
    uploadId: string,
    ownerId: string,
  ): Promise<ContributionRecord | null> {
    const result = await this.pool.query<ContributionRow>(
      `SELECT ${contributionColumns}
       FROM contributions c
       JOIN contribution_files f ON f.contribution_id = c.id
       WHERE c.upload_id = $1 AND c.contributor_id = $2`,
      [uploadId, ownerId],
    );
    return result.rows[0] ? mapContribution(result.rows[0]) : null;
  }

  async listExpiredUploads(): Promise<UploadRecord[]> {
    const result = await this.pool.query<UploadRow>(
      `SELECT id, contributor_id, institution_id, file_name, mime_type, size_bytes,
              storage_id, status, sha256, expires_at
       FROM contribution_uploads
       WHERE expires_at <= now() AND status <> 'submitted'
       ORDER BY expires_at`,
    );
    return result.rows.map(mapUpload);
  }

  async deleteExpiredUpload(uploadId: string): Promise<void> {
    await this.pool.query(
      `DELETE FROM contribution_uploads
       WHERE id = $1 AND expires_at <= now() AND status <> 'submitted'`,
      [uploadId],
    );
  }
}
