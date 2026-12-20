import type { Pool } from "pg";
import { AuthError } from "../auth/errors.js";
import { newId } from "../auth/token.js";
import type {
  AccessRequest,
  AccessRequestStatus,
  ContributorAssignment,
  ContributorPage,
  ContributorSummary,
  InstitutionAccessStore,
} from "./types.js";

interface AccessRequestRow {
  id: string;
  contributor_id: string;
  contributor_name: string;
  contributor_email: string;
  institution_id: string;
  institution_name: string;
  institution_short_name: string;
  institution_slug: string;
  status: AccessRequestStatus;
  requested_at: Date;
  review_notes: string | null;
  reviewed_by: string | null;
  reviewed_at: Date | null;
}

interface AssignmentRow {
  id: string;
  contributor_id: string;
  institution_id: string;
  institution_name: string;
  institution_short_name: string;
  institution_slug: string;
  access_request_id: string;
  status: ContributorAssignment["status"];
  assigned_by: string;
  assigned_at: Date;
  revoked_by: string | null;
  revoked_at: Date | null;
}

const requestColumns = `
  ar.id, ar.contributor_id, u.display_name AS contributor_name,
  u.email AS contributor_email, i.id AS institution_id,
  i.name AS institution_name, i.short_name AS institution_short_name,
  i.slug AS institution_slug, ar.status, ar.requested_at,
  ar.review_notes, ar.reviewed_by, ar.reviewed_at
`;

const assignmentColumns = `
  a.id, a.contributor_id, i.id AS institution_id,
  i.name AS institution_name, i.short_name AS institution_short_name,
  i.slug AS institution_slug, a.access_request_id, a.status,
  a.assigned_by, a.assigned_at, a.revoked_by, a.revoked_at
`;

const mapRequest = (row: AccessRequestRow): AccessRequest => ({
  id: row.id,
  contributorId: row.contributor_id,
  contributorName: row.contributor_name,
  contributorEmail: row.contributor_email,
  institution: {
    id: row.institution_id,
    name: row.institution_name,
    shortName: row.institution_short_name,
    slug: row.institution_slug,
  },
  status: row.status,
  requestedAt: row.requested_at.toISOString(),
  reviewNotes: row.review_notes,
  reviewedBy: row.reviewed_by,
  reviewedAt: row.reviewed_at?.toISOString() ?? null,
});

const mapAssignment = (row: AssignmentRow): ContributorAssignment => ({
  id: row.id,
  contributorId: row.contributor_id,
  institution: {
    id: row.institution_id,
    name: row.institution_name,
    shortName: row.institution_short_name,
    slug: row.institution_slug,
  },
  accessRequestId: row.access_request_id,
  status: row.status,
  assignedBy: row.assigned_by,
  assignedAt: row.assigned_at.toISOString(),
  revokedBy: row.revoked_by,
  revokedAt: row.revoked_at?.toISOString() ?? null,
});

const contributorSelect = `
  SELECT u.id, u.email, u.display_name, u.avatar_url, u.created_at,
         COALESCE(assignments.items, '[]'::jsonb) AS assignments
  FROM users u
  LEFT JOIN LATERAL (
    SELECT jsonb_agg(jsonb_build_object(
      'id', a.id,
      'contributorId', a.contributor_id,
      'institution', jsonb_build_object(
        'id', i.id, 'name', i.name,
        'shortName', i.short_name, 'slug', i.slug
      ),
      'accessRequestId', a.access_request_id,
      'status', a.status,
      'assignedBy', a.assigned_by,
      'assignedAt', a.assigned_at,
      'revokedBy', a.revoked_by,
      'revokedAt', a.revoked_at
    ) ORDER BY a.assigned_at DESC) AS items
    FROM contributor_institution_assignments a
    JOIN institutions i ON i.id = a.institution_id
    WHERE a.contributor_id = u.id AND a.status = 'active'
  ) assignments ON true
  WHERE u.role = 'contributor'
`;

const mapContributor = (row: {
  id: string;
  email: string;
  display_name: string;
  avatar_url: string | null;
  created_at: Date;
  assignments: ContributorAssignment[];
}): ContributorSummary => ({
  id: row.id,
  email: row.email,
  displayName: row.display_name,
  avatarUrl: row.avatar_url,
  createdAt: row.created_at.toISOString(),
  assignments: row.assignments,
});

export class PostgresInstitutionAccessStore implements InstitutionAccessStore {
  constructor(private readonly pool: Pool) {}

  async listRequestsForContributor(
    contributorId: string,
  ): Promise<AccessRequest[]> {
    const result = await this.pool.query<AccessRequestRow>(
      `SELECT ${requestColumns}
       FROM institution_access_requests ar
       JOIN users u ON u.id = ar.contributor_id
       JOIN institutions i ON i.id = ar.institution_id
       WHERE ar.contributor_id = $1
       ORDER BY ar.requested_at DESC, ar.id`,
      [contributorId],
    );
    return result.rows.map(mapRequest);
  }

  async listAssignmentsForContributor(
    contributorId: string,
  ): Promise<ContributorAssignment[]> {
    const result = await this.pool.query<AssignmentRow>(
      `SELECT ${assignmentColumns}
       FROM contributor_institution_assignments a
       JOIN institutions i ON i.id = a.institution_id
       WHERE a.contributor_id = $1 AND a.status = 'active'
       ORDER BY a.assigned_at DESC, a.id`,
      [contributorId],
    );
    return result.rows.map(mapAssignment);
  }

  async submitRequest(
    contributorId: string,
    institutionId: string,
  ): Promise<AccessRequest> {
    const client = await this.pool.connect();
    try {
      await client.query("BEGIN");
      const contributor = await client.query<{ id: string }>(
        `SELECT id FROM users
         WHERE id = $1 AND role = 'contributor' AND status = 'active'
         FOR SHARE`,
        [contributorId],
      );
      if (!contributor.rows[0]) {
        throw new AuthError(
          403,
          "contributor_required",
          "An active contributor account is required to request access.",
        );
      }
      const institution = await client.query<{ is_active: boolean }>(
        `SELECT is_active FROM institutions WHERE id = $1 FOR SHARE`,
        [institutionId],
      );
      if (!institution.rows[0] || !institution.rows[0].is_active) {
        throw new AuthError(
          404,
          "active_institution_not_found",
          "Active institute not found.",
        );
      }
      const activeAssignment = await client.query(
        `SELECT 1 FROM contributor_institution_assignments
         WHERE contributor_id = $1 AND institution_id = $2 AND status = 'active'`,
        [contributorId, institutionId],
      );
      if (activeAssignment.rowCount) {
        throw new AuthError(
          409,
          "already_assigned",
          "This contributor already has access to the institute.",
        );
      }
      const inserted = await client.query<{ id: string }>(
        `INSERT INTO institution_access_requests
           (id, contributor_id, institution_id)
         VALUES ($1, $2, $3)
         RETURNING id`,
        [newId(), contributorId, institutionId],
      );
      const result = await client.query<AccessRequestRow>(
        `SELECT ${requestColumns}
         FROM institution_access_requests ar
         JOIN users u ON u.id = ar.contributor_id
         JOIN institutions i ON i.id = ar.institution_id
         WHERE ar.id = $1`,
        [inserted.rows[0].id],
      );
      await client.query("COMMIT");
      return mapRequest(result.rows[0]);
    } catch (error) {
      await client.query("ROLLBACK");
      throw error;
    } finally {
      client.release();
    }
  }

  async listRequests(input: {
    status: AccessRequestStatus;
    search: string;
    page: number;
    pageSize: number;
  }) {
    const values = [input.status, `%${input.search}%`];
    const where = `ar.status = $1 AND (
      $2 = '%%' OR u.display_name ILIKE $2 OR u.email ILIKE $2
      OR i.name ILIKE $2 OR i.short_name ILIKE $2
    )`;
    const count = await this.pool.query<{ total: string }>(
      `SELECT count(*)::text AS total
       FROM institution_access_requests ar
       JOIN users u ON u.id = ar.contributor_id
       JOIN institutions i ON i.id = ar.institution_id
       WHERE ${where}`,
      values,
    );
    const result = await this.pool.query<AccessRequestRow>(
      `SELECT ${requestColumns}
       FROM institution_access_requests ar
       JOIN users u ON u.id = ar.contributor_id
       JOIN institutions i ON i.id = ar.institution_id
       WHERE ${where}
       ORDER BY ar.requested_at ASC, ar.id
       LIMIT $3 OFFSET $4`,
      [...values, input.pageSize, (input.page - 1) * input.pageSize],
    );
    return {
      items: result.rows.map(mapRequest),
      total: Number(count.rows[0].total),
      page: input.page,
      pageSize: input.pageSize,
    };
  }

  async decideRequest(input: {
    requestId: string;
    reviewerId: string;
    decision: Exclude<AccessRequestStatus, "pending">;
    reviewNotes: string | null;
  }) {
    const client = await this.pool.connect();
    try {
      await client.query("BEGIN");
      const pending = await client.query<AccessRequestRow>(
        `SELECT ${requestColumns}
         FROM institution_access_requests ar
         JOIN users u ON u.id = ar.contributor_id
         JOIN institutions i ON i.id = ar.institution_id
         WHERE ar.id = $1
         FOR UPDATE OF ar`,
        [input.requestId],
      );
      const request = pending.rows[0];
      if (!request) {
        throw new AuthError(
          404,
          "request_not_found",
          "Access request not found.",
        );
      }
      if (request.status !== "pending") {
        throw new AuthError(
          409,
          "request_already_reviewed",
          "This request has already been reviewed.",
        );
      }
      if (request.contributor_id === input.reviewerId) {
        throw new AuthError(
          403,
          "self_review_denied",
          "A contributor cannot review their own request.",
        );
      }
      if (input.decision === "approved") {
        const contributor = await client.query<{ id: string }>(
          `SELECT id FROM users
           WHERE id = $1 AND role = 'contributor' AND status = 'active'
           FOR SHARE`,
          [request.contributor_id],
        );
        if (!contributor.rows[0]) {
          throw new AuthError(
            409,
            "contributor_inactive",
            "Only an active contributor can be assigned institute access.",
          );
        }
        const institution = await client.query<{ is_active: boolean }>(
          `SELECT is_active FROM institutions WHERE id = $1 FOR SHARE`,
          [request.institution_id],
        );
        if (!institution.rows[0]?.is_active) {
          throw new AuthError(
            409,
            "institution_inactive",
            "An inactive institute cannot receive a new assignment.",
          );
        }
        const assignment = await client.query(
          `SELECT 1 FROM contributor_institution_assignments
           WHERE contributor_id = $1 AND institution_id = $2 AND status = 'active'`,
          [request.contributor_id, request.institution_id],
        );
        if (assignment.rowCount) {
          throw new AuthError(
            409,
            "already_assigned",
            "This contributor already has an active assignment.",
          );
        }
      }
      await client.query(
        `UPDATE institution_access_requests
         SET status = $2, review_notes = $3, reviewed_by = $4, reviewed_at = now()
         WHERE id = $1`,
        [input.requestId, input.decision, input.reviewNotes, input.reviewerId],
      );

      let createdAssignment: ContributorAssignment | null = null;
      if (input.decision === "approved") {
        const inserted = await client.query<{ id: string }>(
          `INSERT INTO contributor_institution_assignments
             (id, contributor_id, institution_id, access_request_id, assigned_by)
           VALUES ($1, $2, $3, $4, $5)
           RETURNING id`,
          [
            newId(),
            request.contributor_id,
            request.institution_id,
            request.id,
            input.reviewerId,
          ],
        );
        const assignment = await client.query<AssignmentRow>(
          `SELECT ${assignmentColumns}
           FROM contributor_institution_assignments a
           JOIN institutions i ON i.id = a.institution_id
           WHERE a.id = $1`,
          [inserted.rows[0].id],
        );
        createdAssignment = mapAssignment(assignment.rows[0]);
      }
      const reviewed = await client.query<AccessRequestRow>(
        `SELECT ${requestColumns}
         FROM institution_access_requests ar
         JOIN users u ON u.id = ar.contributor_id
         JOIN institutions i ON i.id = ar.institution_id
         WHERE ar.id = $1`,
        [input.requestId],
      );
      await client.query("COMMIT");
      return {
        request: mapRequest(reviewed.rows[0]),
        assignment: createdAssignment,
      };
    } catch (error) {
      await client.query("ROLLBACK");
      throw error;
    } finally {
      client.release();
    }
  }

  async listContributors(input: {
    search: string;
    page: number;
    pageSize: number;
  }): Promise<ContributorPage> {
    const search = `%${input.search}%`;
    const where = `($1 = '%%' OR u.display_name ILIKE $1 OR u.email ILIKE $1)`;
    const count = await this.pool.query<{ total: string }>(
      `SELECT count(*)::text AS total FROM users u
       WHERE u.role = 'contributor' AND ${where}`,
      [search],
    );
    const result = await this.pool.query<{
      id: string;
      email: string;
      display_name: string;
      avatar_url: string | null;
      created_at: Date;
      assignments: ContributorAssignment[];
    }>(
      `${contributorSelect} AND ${where}
       ORDER BY u.display_name, u.id
       LIMIT $2 OFFSET $3`,
      [search, input.pageSize, (input.page - 1) * input.pageSize],
    );
    return {
      items: result.rows.map(mapContributor),
      total: Number(count.rows[0].total),
      page: input.page,
      pageSize: input.pageSize,
    };
  }

  async getContributor(id: string): Promise<ContributorSummary | null> {
    const result = await this.pool.query<{
      id: string;
      email: string;
      display_name: string;
      avatar_url: string | null;
      created_at: Date;
      assignments: ContributorAssignment[];
    }>(`${contributorSelect} AND u.id = $1`, [id]);
    return result.rows[0] ? mapContributor(result.rows[0]) : null;
  }

  async revokeAssignment(input: {
    assignmentId: string;
    reviewerId: string;
  }): Promise<ContributorAssignment | null> {
    const result = await this.pool.query<AssignmentRow>(
      `WITH revoked AS (
         UPDATE contributor_institution_assignments
         SET status = 'revoked', revoked_by = $2, revoked_at = now()
         WHERE id = $1 AND status = 'active'
         RETURNING *
       )
       SELECT ${assignmentColumns.replaceAll("a.", "revoked.")}
       FROM revoked
       JOIN institutions i ON i.id = revoked.institution_id`,
      [input.assignmentId, input.reviewerId],
    );
    return result.rows[0] ? mapAssignment(result.rows[0]) : null;
  }
}
