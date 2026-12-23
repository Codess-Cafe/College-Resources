import {
  contributionColumns,
  mapContribution,
  type ContributionRow,
} from "./contributions/postgres_store.js";
import { toApiContribution } from "./contributions/routes.js";
import { Router } from "express";
import type { Pool } from "pg";
import { readFile } from "node:fs/promises";
import { AuthError } from "./auth/errors.js";
import { digest, drivePdf } from "./contributions/drive.js";
import type { LocalPrivateFileStorage } from "./contributions/private_storage.js";

const uuid = /^[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}$/i;

// Mounted after the application's /admin role guard.
export function integrationRouter(
  pool: Pool,
  storage: LocalPrivateFileStorage,
) {
  const router = Router();
  router.post("/admin/contributors/grants", async (req, res) => {
    const email =
      typeof req.body?.email === "string"
        ? req.body.email.trim().toLowerCase()
        : "";
    const institution = req.body?.institutionId;
    if (
      !/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email) ||
      email.length > 254 ||
      typeof institution !== "string" ||
      !uuid.test(institution)
    )
      throw new AuthError(
        400,
        "invalid_grant",
        "Provide a Google email and institution.",
      );
    const client = await pool.connect();
    try {
      await client.query("BEGIN");
      await client.query("SELECT pg_advisory_xact_lock(hashtext($1))", [email]);
      const users = await client.query(
        "SELECT id,role,status FROM users WHERE lower(email)=$1 FOR UPDATE",
        [email],
      );
      const user = users.rows[0];
      if (
        users.rows.length > 1 ||
        (user && (user.role === "admin" || user.status !== "active"))
      )
        throw new AuthError(
          409,
          "invalid_account",
          "Cannot grant access to this account.",
        );
      if (req.body.cancel === true) {
        await client.query(
          "DELETE FROM contributor_invites WHERE email=$1 AND institution_id=$2",
          [email, institution],
        );
      } else {
        const active = await client.query(
          "SELECT id FROM institutions WHERE id=$1 AND is_active FOR SHARE",
          [institution],
        );
        if (!active.rowCount)
          throw new AuthError(
            400,
            "invalid_institution",
            "Select an active institution.",
          );
        await client.query(
          `INSERT INTO contributor_invites(email,institution_id,assigned_by)
          VALUES ($1,$2,$3) ON CONFLICT DO NOTHING`,
          [email, institution, res.locals.authUser.id],
        );
        if (user)
          await client.query("SELECT claim_contributor_invites($1)", [user.id]);
      }
      await client.query("COMMIT");
      res.status(204).end();
    } catch (error) {
      await client.query("ROLLBACK");
      throw error;
    } finally {
      client.release();
    }
  });

  router.get("/admin/contributions", async (_req, res) => {
    const result =
      await pool.query<ContributionRow>(`SELECT ${contributionColumns}
      FROM contributions c JOIN contribution_files f ON c.id=f.contribution_id
      ORDER BY c.submitted_at DESC LIMIT 100`);
    res
      .set("Cache-Control", "no-store")
      .json(result.rows.map((row) => ({
        ...toApiContribution(mapContribution(row)),
        contributorId: row.contributor_id,
      })));
  });

  for (const admin of [true, false]) {
    router.get(
      admin ? "/admin/contributions/:id/pdf" : "/resources/:id/pdf",
      async (req, res) => {
        const id = String(req.params.id);
        const missing = new AuthError(404, "not_found", "PDF unavailable.");
        if (!uuid.test(id)) throw missing;
        const result = await pool.query(
          `SELECT c.drive_id,f.storage_id,f.sha256 FROM contributions c
        JOIN contribution_files f ON f.contribution_id=c.id WHERE f.validation_status='validated'
        AND ${admin ? "c.id=$1" : "c.resource_id=$1 AND c.status='approved' AND c.published_at <= now()"}`,
          [id],
        );
        const file = result.rows[0];
        if (!file) throw missing;
        const bytes = file.storage_id
          ? await readFile(storage.filePath(file.storage_id))
          : await drivePdf(file.drive_id);
        if (digest(bytes) !== file.sha256)
          throw new AuthError(
            409,
            "document_changed",
            "This PDF has changed and requires review.",
          );
        res
          .set({
            "Cache-Control": "private, no-store",
            "Accept-Ranges": "bytes",
            "X-Content-Type-Options": "nosniff",
          })
          .type("application/pdf");
        const ranges = req.range(bytes.length);
        if (ranges === -1) {
          res
            .set("Content-Range", "bytes */" + bytes.length)
            .status(416)
            .end();
          return;
        }
        if (
          Array.isArray(ranges) &&
          ranges.length === 1 &&
          ranges.type === "bytes"
        ) {
          const { start, end } = ranges[0];
          res
            .set("Content-Range", `bytes ${start}-${end}/${bytes.length}`)
            .status(206)
            .send(bytes.subarray(start, end + 1));
        } else res.send(bytes);
      },
    );
  }
  return router;
}
