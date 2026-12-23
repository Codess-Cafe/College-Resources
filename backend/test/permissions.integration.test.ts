import { PostgresAuthStore } from "../src/auth/postgres_store.js";
import { PostgresContributionStore } from "../src/contributions/postgres_store.js";
import { ContributionService } from "../src/contributions/service.js";
import test from "node:test";
import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { randomUUID } from "node:crypto";
import { Client, type Pool } from "pg";
import express from "express";
import request from "supertest";
import { integrationRouter } from "../src/integration.js";
import { LocalPrivateFileStorage } from "../src/contributions/private_storage.js";

test(
  "migration 005: pending Google grants, revocation and unpublished PDFs",
  { skip: !process.env.TEST_MIGRATION_DATABASE_URL },
  async (t) => {
    const db = new Client({
      connectionString: process.env.TEST_MIGRATION_DATABASE_URL,
    });
    await db.connect();
    try {
      await db.query("BEGIN");
      await db.query(
        await readFile("migrations/005_contributor_sources.sql", "utf8"),
      );
      const admin = randomUUID(),
        institution = randomUUID();
      const email = randomUUID() + "@example.test";
      await db.query(
        `INSERT INTO users(id,email,display_name,role) VALUES ($1,'admin@example.test','A','admin')`,
        [admin],
      );
      await db.query(
        `INSERT INTO institutions(id,name,short_name,slug,website_url) VALUES ($1,'Test','Test',$2,'https://example.test')`,
        [institution, institution],
      );
      // Keep service transactions inside the test's rollback boundary.
      const commands: Record<string, string> = {
        BEGIN: "SAVEPOINT service_call",
        COMMIT: "RELEASE SAVEPOINT service_call",
        ROLLBACK: "ROLLBACK TO SAVEPOINT service_call",
      };
      const pool = {
        query: db.query.bind(db),
        connect: async () => ({
          query: (sql: string, params: unknown[]) =>
            db.query(commands[sql] ?? sql, params),
          release: () => {},
        }),
      } as unknown as Pool;
      const storage = new LocalPrivateFileStorage();
      const app = express()
        .use(express.json())
        .use((_req, res, next) => {
          res.locals.authUser = { id: admin };
          next();
        })
        .use(integrationRouter(pool, storage))
        .use(((err, _req, res, _next) =>
          res
            .status(err.status ?? 500)
            .json({ code: err.code })) as express.ErrorRequestHandler);
      const grant = () =>
        request(app)
          .post("/admin/contributors/grants")
          .send({ email: email.toUpperCase(), institutionId: institution })
          .expect(204);
      await grant();
      const auth = new PostgresAuthStore(pool);
      const sub = randomUUID();
      const account = await auth.createGoogleUser(
        { sub, email, name: "Student", picture: null },
        "user",
      );
      const user = account.id;
      assert.equal(account.role, "contributor");
      const active = async () =>
        (
          await db.query(
            "SELECT id FROM contributor_institution_assignments WHERE contributor_id=$1 AND status='active'",
            [user],
          )
        ).rowCount;
      assert.equal(await active(), 1);
      await db.query(
        "UPDATE contributor_institution_assignments SET status='revoked',revoked_at=now(),revoked_by=$2 WHERE contributor_id=$1",
        [user, admin],
      );
      assert.equal((await auth.findUserByGoogleSub(sub))?.role, "user");
      await grant();
      await grant();
      assert.equal(await active(), 1);
      const service = new ContributionService(
        new PostgresContributionStore(pool),
        storage,
        {
          resolveCourse: async (courseId) => ({
            institutionId: institution,
            programmeId: randomUUID(),
            semester: 1,
            courseId,
          }),
        },
      );
      const pdf = "%PDF-1.4\nTest-" + randomUUID() + "\n%%EOF";
      let content = pdf;
      t.mock.method(globalThis, "fetch", async () => new Response(content));
      const link =
        "https://drive.google.com/file/d/TestPdf1234/view?usp=sharing";
      const entry = await service.submit(user, {
        uploadId: null,
        institutionId: institution,
        title: "Notes",
        courseId: randomUUID(),
        type: "notes",
        format: "typed",
        rightsDeclaration: true,
        rightsBasis: "Original",
        sourceUrl: link,
        unitIds: [],
        examDetails: null,
      });
      assert.equal(entry.status, "pending");
      assert.equal(entry.driveId, "TestPdf1234");
      assert.equal(entry.sourceUrl, link);
      assert.equal(entry.uploadId, null);
      assert.equal(
        (
          await db.query(
            "SELECT storage_id FROM contribution_files WHERE contribution_id=$1",
            [entry.id],
          )
        ).rows[0].storage_id,
        null,
      );
      await request(app)
        .get("/admin/contributions/" + entry.id + "/pdf")
        .expect(200);
      const url = "/resources/" + entry.resourceId + "/pdf";
      await request(app).get(url).expect(404);
      await db.query(
        "UPDATE contributions SET status='approved',reviewed_by=$2,reviewed_at=now() WHERE id=$1",
        [entry.id, admin],
      );
      await request(app).get(url).expect(404);
      await db.query(
        "UPDATE contributions SET published_at=now() WHERE id=$1",
        [entry.id],
      );
      const partial = await request(app)
        .get(url)
        .set("Range", "bytes=0-4")
        .expect(206);
      assert.equal(partial.body.toString(), "%PDF-");
      await request(app).get(url).set("Range", "bytes=500-600").expect(416);
      content = pdf.replace("Test", "Changed");
      await request(app).get(url).expect(409);
    } finally {
      await db.query("ROLLBACK");
      await db.end();
    }
  },
);
