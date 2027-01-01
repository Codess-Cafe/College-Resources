import type { Pool } from "pg";
import { AuthError } from "../auth/errors.js";
import { newId } from "../auth/token.js";
import type { Institution } from "../institutions/types.js";
import type {
  CreateInstitutionRequestInput,
  InstitutionRequest,
  InstitutionRequestList,
  InstitutionRequestStatus,
  InstitutionRequestStore,
  ReviewInstitutionRequestInput,
} from "./types.js";

const MAX_PENDING_PER_STUDENT = 5;

const allowedTransitions: Record<
  InstitutionRequestStatus,
  readonly InstitutionRequestStatus[]
> = {
  pending: ["in_review", "added", "rejected", "duplicate"],
  in_review: ["added", "rejected", "duplicate"],
  added: [],
  rejected: [],
  duplicate: [],
};

interface InstitutionRequestRow {
  id: string;
  student_user_id: string;
  student_name_snapshot: string;
  student_email_snapshot: string;
  college_name: string;
  branch_name: string;
  semester: number;
  subject_name: string | null;
  status: InstitutionRequestStatus;
  review_notes: string | null;
  linked_institution_id: string | null;
  linked_institution_name: string | null;
  linked_institution_short_name: string | null;
  linked_institution_slug: string | null;
  linked_institution_is_active: boolean | null;
  duplicate_of_request_id: string | null;
  reviewed_by: string | null;
  reviewer_name: string | null;
  reviewed_at: Date | string | null;
  created_at: Date | string;
  updated_at: Date | string;
}

const mapRequest = (row: InstitutionRequestRow): InstitutionRequest => ({
  id: row.id,
  studentUserId: row.student_user_id,
  studentName: row.student_name_snapshot,
  studentEmail: row.student_email_snapshot,
  collegeName: row.college_name,
  branchName: row.branch_name,
  semester: Number(row.semester),
  subjectName: row.subject_name,
  status: row.status,
  reviewNotes: row.review_notes,
  linkedInstitutionId: row.linked_institution_id,
  linkedInstitution:
    row.linked_institution_id &&
    row.linked_institution_name &&
    row.linked_institution_short_name &&
    row.linked_institution_slug &&
    row.linked_institution_is_active !== null
      ? {
          id: row.linked_institution_id,
          name: row.linked_institution_name,
          shortName: row.linked_institution_short_name,
          slug: row.linked_institution_slug,
          isActive: row.linked_institution_is_active,
        }
      : null,
  duplicateOfRequestId: row.duplicate_of_request_id,
  reviewedBy: row.reviewed_by,
  reviewerName: row.reviewer_name,
  reviewedAt: row.reviewed_at ? new Date(row.reviewed_at).toISOString() : null,
  createdAt: new Date(row.created_at).toISOString(),
  updatedAt: new Date(row.updated_at).toISOString(),
});

const selectClause = `
  SELECT r.id,
         r.student_user_id,
         r.student_name_snapshot,
         r.student_email_snapshot,
         r.college_name,
         r.branch_name,
         r.semester,
         r.subject_name,
         r.status,
         r.review_notes,
         r.linked_institution_id,
         i.name AS linked_institution_name,
         i.short_name AS linked_institution_short_name,
         i.slug AS linked_institution_slug,
         i.is_active AS linked_institution_is_active,
         r.duplicate_of_request_id,
         r.reviewed_by,
         rev.display_name AS reviewer_name,
         r.reviewed_at,
         r.created_at,
         r.updated_at
  FROM institution_requests r
  LEFT JOIN institutions i ON i.id = r.linked_institution_id
  LEFT JOIN users rev ON rev.id = r.reviewed_by
`;

interface InstitutionRow {
  id: string;
  name: string;
  short_name: string;
  slug: string;
  website_url: string;
  is_active: boolean;
  created_at: Date | string;
  updated_at: Date | string;
}

const mapInstitution = (row: InstitutionRow): Institution => ({
  id: row.id,
  name: row.name,
  shortName: row.short_name,
  slug: row.slug,
  websiteUrl: row.website_url,
  isActive: row.is_active,
  createdAt: new Date(row.created_at).toISOString(),
  updatedAt: new Date(row.updated_at).toISOString(),
});

export class PostgresInstitutionRequestStore
  implements InstitutionRequestStore
{
  constructor(private readonly pool: Pool) {}

  async create(
    input: CreateInstitutionRequestInput,
  ): Promise<InstitutionRequest> {
    const client = await this.pool.connect();
    try {
      await client.query("BEGIN");
      await client.query(
        "SELECT pg_advisory_xact_lock(hashtextextended($1, 0))",
        [input.studentUserId],
      );

      const duplicate = await client.query<{ id: string }>(
        `SELECT id FROM institution_requests
         WHERE student_user_id = $1
           AND lower(trim(college_name)) = lower(trim($2))
           AND lower(trim(branch_name)) = lower(trim($3))
           AND semester = $4
           AND coalesce(lower(trim(subject_name)), '') = coalesce(lower(trim($5)), '')
           AND status IN ('pending', 'in_review')
         LIMIT 1`,
        [
          input.studentUserId,
          input.collegeName,
          input.branchName,
          input.semester,
          input.subjectName,
        ],
      );
      if (duplicate.rows[0]) {
        throw new AuthError(
          409,
          "duplicate_institution_request",
          "You already have an active request for this college, branch, semester, and subject.",
        );
      }

      const pendingCount = await client.query<{ total: string }>(
        `SELECT count(*)::text AS total
         FROM institution_requests
         WHERE student_user_id = $1 AND status = 'pending'`,
        [input.studentUserId],
      );
      if (Number(pendingCount.rows[0]?.total ?? 0) >= MAX_PENDING_PER_STUDENT) {
        throw new AuthError(
          409,
          "pending_request_limit_reached",
          `You already have ${MAX_PENDING_PER_STUDENT} pending requests waiting for review.`,
        );
      }

      const id = newId();
      await client.query(
        `INSERT INTO institution_requests
          (id, student_user_id, student_name_snapshot, student_email_snapshot,
           college_name, branch_name, semester, subject_name, status)
         VALUES ($1, $2, $3, $4, $5, $6, $7, $8, 'pending')`,
        [
          id,
          input.studentUserId,
          input.studentName,
          input.studentEmail,
          input.collegeName,
          input.branchName,
          input.semester,
          input.subjectName,
        ],
      );

      const loaded = await client.query<InstitutionRequestRow>(
        `${selectClause} WHERE r.id = $1`,
        [id],
      );
      await client.query("COMMIT");
      return mapRequest(loaded.rows[0]);
    } catch (error) {
      await client.query("ROLLBACK");
      throw error;
    } finally {
      client.release();
    }
  }

  async list(input: {
    status: InstitutionRequestStatus | "all";
    search: string;
    page: number;
    pageSize: number;
  }): Promise<InstitutionRequestList> {
    const values: unknown[] = [];
    const conditions: string[] = [];
    if (input.status !== "all") {
      values.push(input.status);
      conditions.push(`r.status = $${values.length}`);
    }
    if (input.search) {
      values.push(`%${input.search}%`);
      const param = `$${values.length}`;
      conditions.push(
        `(r.college_name ILIKE ${param}
          OR r.branch_name ILIKE ${param}
          OR r.student_name_snapshot ILIKE ${param}
          OR r.student_email_snapshot ILIKE ${param}
          OR coalesce(r.subject_name, '') ILIKE ${param})`,
      );
    }
    const where = conditions.length ? `WHERE ${conditions.join(" AND ")}` : "";
    const countResult = await this.pool.query<{ total: string }>(
      `SELECT count(*)::text AS total FROM institution_requests r ${where}`,
      values,
    );
    const total = Number(countResult.rows[0]?.total ?? 0);
    const offset = (input.page - 1) * input.pageSize;
    const result = await this.pool.query<InstitutionRequestRow>(
      `${selectClause} ${where}
       ORDER BY r.created_at DESC, r.id DESC
       LIMIT $${values.length + 1} OFFSET $${values.length + 2}`,
      [...values, input.pageSize, offset],
    );
    return {
      items: result.rows.map(mapRequest),
      total,
      page: input.page,
      pageSize: input.pageSize,
    };
  }

  async get(id: string): Promise<InstitutionRequest | null> {
    const result = await this.pool.query<InstitutionRequestRow>(
      `${selectClause} WHERE r.id = $1`,
      [id],
    );
    return result.rows[0] ? mapRequest(result.rows[0]) : null;
  }

  async review(input: ReviewInstitutionRequestInput): Promise<{
    request: InstitutionRequest;
    createdInstitution?: Institution;
  }> {
    const client = await this.pool.connect();
    try {
      await client.query("BEGIN");
      const currentResult = await client.query<{
        id: string;
        status: InstitutionRequestStatus;
      }>(
        `SELECT id, status FROM institution_requests WHERE id = $1 FOR UPDATE`,
        [input.requestId],
      );
      const current = currentResult.rows[0];
      if (!current) {
        throw new AuthError(
          404,
          "institution_request_not_found",
          "Institution request not found.",
        );
      }
      if (!allowedTransitions[current.status].includes(input.status)) {
        throw new AuthError(
          409,
          "invalid_status_transition",
          `Cannot transition request from ${current.status} to ${input.status}.`,
        );
      }

      let linkedInstitutionId = input.linkedInstitutionId;
      let createdInstitution: Institution | undefined;

      if (input.status === "added") {
        if (input.newInstitution) {
          const inserted = await client.query<InstitutionRow>(
            `INSERT INTO institutions (id, name, short_name, slug, website_url)
             VALUES ($1, $2, $3, $4, $5)
             RETURNING id, name, short_name, slug, website_url, is_active, created_at, updated_at`,
            [
              newId(),
              input.newInstitution.name,
              input.newInstitution.shortName,
              input.newInstitution.slug,
              input.newInstitution.websiteUrl,
            ],
          );
          createdInstitution = mapInstitution(inserted.rows[0]);
          linkedInstitutionId = createdInstitution.id;
        } else {
          if (!linkedInstitutionId) {
            throw new AuthError(
              400,
              "linked_institution_required",
              "Select an existing institution or create a new one before marking as added.",
            );
          }
          const institution = await client.query<{ id: string }>(
            `SELECT id FROM institutions WHERE id = $1 AND is_active = true`,
            [linkedInstitutionId],
          );
          if (!institution.rows[0]) {
            throw new AuthError(
              404,
              "institution_not_found",
              "Active institution not found.",
            );
          }
        }
      } else {
        linkedInstitutionId = null;
      }

      let duplicateOfRequestId = input.duplicateOfRequestId;
      if (input.status === "duplicate" && duplicateOfRequestId) {
        if (duplicateOfRequestId === input.requestId) {
          throw new AuthError(
            400,
            "invalid_duplicate_reference",
            "A request cannot be marked as a duplicate of itself.",
          );
        }
        const target = await client.query<{ id: string }>(
          `SELECT id FROM institution_requests WHERE id = $1`,
          [duplicateOfRequestId],
        );
        if (!target.rows[0]) {
          throw new AuthError(
            404,
            "duplicate_request_not_found",
            "Referenced duplicate request not found.",
          );
        }
      } else if (input.status !== "duplicate") {
        duplicateOfRequestId = null;
      }

      await client.query(
        `UPDATE institution_requests
         SET status = $2,
             review_notes = COALESCE($3, review_notes),
             linked_institution_id = $4,
             duplicate_of_request_id = $5,
             reviewed_by = $6,
             reviewed_at = now(),
             updated_at = now()
         WHERE id = $1`,
        [
          input.requestId,
          input.status,
          input.reviewNotes,
          linkedInstitutionId,
          duplicateOfRequestId,
          input.reviewerId,
        ],
      );

      const updated = await client.query<InstitutionRequestRow>(
        `${selectClause} WHERE r.id = $1`,
        [input.requestId],
      );
      await client.query("COMMIT");
      return {
        request: mapRequest(updated.rows[0]),
        createdInstitution,
      };
    } catch (error) {
      await client.query("ROLLBACK");
      throw error;
    } finally {
      client.release();
    }
  }
}
