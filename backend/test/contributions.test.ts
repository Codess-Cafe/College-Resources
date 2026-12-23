import assert from "node:assert/strict";
import { mkdtemp, readdir, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { describe, it } from "node:test";
import express, { type ErrorRequestHandler } from "express";
import request from "supertest";
import { AuthError } from "../src/auth/errors.js";
import { AuthService } from "../src/auth/service.js";
import { hashToken } from "../src/auth/token.js";
import type {
  AccountIntent,
  AuthStore,
  GoogleIdentity,
  GoogleIdentityVerifier,
  StoredUser,
} from "../src/auth/types.js";
import { createContributionRouter } from "../src/contributions/routes.js";
import { LocalPrivateFileStorage } from "../src/contributions/private_storage.js";
import {
  ContributionService,
  UnavailableAcademicCatalog,
} from "../src/contributions/service.js";
import type {
  AcademicCatalog,
  AcademicContext,
  ContributionRecord,
  ContributionStore,
  UploadRecord,
} from "../src/contributions/types.js";

const STUDENT_ID = "00000000-0000-4000-8000-000000000001";
const CONTRIBUTOR_ID = "00000000-0000-4000-8000-000000000002";
const ADMIN_ID = "00000000-0000-4000-8000-000000000003";
const OTHER_CONTRIBUTOR_ID = "00000000-0000-4000-8000-000000000007";
const COURSE_ID = "00000000-0000-4000-8000-000000000004";
const INSTITUTION_ID = "00000000-0000-4000-8000-000000000005";
const PROGRAMME_ID = "00000000-0000-4000-8000-000000000006";
const STUDENT_TOKEN = "student-token-012345678901234567890123";
const CONTRIBUTOR_TOKEN = "contributor-token-012345678901234567890";
const OTHER_CONTRIBUTOR_TOKEN = "other-contributor-token-0123456789012345";
const ADMIN_TOKEN = "administrator-token-012345678901234567890";
const PDF = Buffer.from("%PDF-1.7\n1 0 obj\n<< /Type /Catalog >>\nendobj\n%%EOF\n");
const context: AcademicContext = {
  institutionId: INSTITUTION_ID,
  programmeId: PROGRAMME_ID,
  semester: 4,
  courseId: COURSE_ID,
};

class TestAuthStore implements AuthStore {
  private readonly tokens = new Map<string, StoredUser>();
  private readonly users: StoredUser[] = [
    {
      id: STUDENT_ID,
      email: "student@example.test",
      displayName: "Student",
      avatarUrl: null,
      institutionId: null,
      role: "user",
      status: "active",
    },
    {
      id: CONTRIBUTOR_ID,
      email: "contributor@example.test",
      displayName: "Contributor",
      avatarUrl: null,
      institutionId: null,
      role: "contributor",
      status: "active",
    },
    {
      id: ADMIN_ID,
      email: "admin@example.test",
      displayName: "Administrator",
      avatarUrl: null,
      institutionId: null,
      role: "admin",
      status: "active",
    },
    {
      id: OTHER_CONTRIBUTOR_ID,
      email: "other-contributor@example.test",
      displayName: "Other contributor",
      avatarUrl: null,
      institutionId: null,
      role: "contributor",
      status: "active",
    },
  ];

  constructor() {
    this.tokens.set(hashToken(STUDENT_TOKEN), this.users[0]);
    this.tokens.set(hashToken(CONTRIBUTOR_TOKEN), this.users[1]);
    this.tokens.set(hashToken(ADMIN_TOKEN), this.users[2]);
    this.tokens.set(hashToken(OTHER_CONTRIBUTOR_TOKEN), this.users[3]);
  }

  async findUserByGoogleSub(): Promise<StoredUser | null> {
    return null;
  }
  async createGoogleUser(
    _identity: GoogleIdentity,
    _intent: AccountIntent,
  ): Promise<StoredUser> {
    throw new Error("Not used by contribution tests.");
  }
  async createSession(): Promise<void> {}
  async rotateSession(): Promise<StoredUser | null> {
    return null;
  }
  async findUserByAccessTokenHash(hash: string): Promise<StoredUser | null> {
    return this.tokens.get(hash) ?? null;
  }
  async revokeSession(): Promise<void> {}
}

class TestContributionStore implements ContributionStore {
  readonly uploads = new Map<string, UploadRecord>();
  readonly contributions = new Map<string, ContributionRecord>();
  private readonly checksums = new Set<string>();
  readonly assignments = new Set([
    `${CONTRIBUTOR_ID}:${INSTITUTION_ID}`,
    `${OTHER_CONTRIBUTOR_ID}:${INSTITUTION_ID}`,
  ]);

  async hasActiveAssignment(contributorId: string, institutionId: string) {
    return this.assignments.has(`${contributorId}:${institutionId}`);
  }
  async createUpload(upload: UploadRecord): Promise<void> {
    this.uploads.set(upload.id, upload);
  }
  async getUpload(uploadId: string, ownerId: string): Promise<UploadRecord | null> {
    const upload = this.uploads.get(uploadId);
    return upload?.ownerId === ownerId ? upload : null;
  }
  async completeUpload(
    uploadId: string,
    ownerId: string,
    sha256: string,
  ): Promise<void> {
    if (this.checksums.has(sha256)) {
      throw Object.assign(new Error("Duplicate checksum."), { code: "23505" });
    }
    const upload = await this.getUpload(uploadId, ownerId);
    if (!upload || upload.status !== "created") {
      throw new Error("Upload is unavailable.");
    }
    upload.status = "uploaded";
    upload.sha256 = sha256;
    this.checksums.add(sha256);
  }
  async failUpload(uploadId: string, ownerId: string): Promise<void> {
    const upload = await this.getUpload(uploadId, ownerId);
    if (upload?.status === "created") upload.status = "failed";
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
    if (
      !(await this.hasActiveAssignment(
        input.contributorId,
        input.context.institutionId,
      ))
    ) {
      throw new Error("An active institution assignment is required to submit.");
    }
    const upload = this.uploads.get(input.uploadId!);
    assert.ok(upload);
    upload.status = "submitted";
    const contribution: ContributionRecord = {
      ...input,
      status: "pending",
      rejectionReason: null,
      reviewedBy: null,
      reviewedAt: null,
      pointsAwarded: 0,
    };
    this.contributions.set(contribution.id, contribution);
    return contribution;
  }
  async listMine(ownerId: string): Promise<ContributionRecord[]> {
    return [...this.contributions.values()].filter(
      (entry) => entry.contributorId === ownerId,
    );
  }
  async getMine(
    contributionId: string,
    ownerId: string,
  ): Promise<ContributionRecord | null> {
    const contribution = this.contributions.get(contributionId);
    return contribution?.contributorId === ownerId ? contribution : null;
  }
  async getContributionByUpload(
    uploadId: string,
    ownerId: string,
  ): Promise<ContributionRecord | null> {
    return (
      [...this.contributions.values()].find(
        (entry) =>
          entry.uploadId === uploadId && entry.contributorId === ownerId,
      ) ?? null
    );
  }
  async listExpiredUploads(): Promise<UploadRecord[]> {
    return [...this.uploads.values()].filter(
      (upload) => upload.expiresAt.getTime() <= Date.now(),
    );
  }
  async deleteExpiredUpload(uploadId: string): Promise<void> {
    this.uploads.delete(uploadId);
  }
}

class TestAcademicCatalog implements AcademicCatalog {
  async resolveCourse(
    courseId: string,
    unitIds: string[],
  ): Promise<AcademicContext> {
    if (courseId !== COURSE_ID || unitIds.length > 0) {
      throw new AuthError(400, "invalid_academic_context", "Course not found.");
    }
    return context;
  }
}

class CrossInstitutionCatalog extends TestAcademicCatalog {
  override async resolveCourse(
    courseId: string,
    unitIds: string[],
  ): Promise<AcademicContext> {
    const resolved = await super.resolveCourse(courseId, unitIds);
    return {
      ...resolved,
      institutionId: "00000000-0000-4000-8000-000000000008",
    };
  }
}

const fixture = async (
  catalog: AcademicCatalog = new TestAcademicCatalog(),
) => {
  const directory = await mkdtemp(join(tmpdir(), "b5-contributions-test-"));
  const storage = new LocalPrivateFileStorage(directory);
  await storage.initialize();
  const store = new TestContributionStore();
  const google: GoogleIdentityVerifier = {
    verifyIdToken: async () => {
      throw new Error("Not used by contribution tests.");
    },
    exchangeAuthorizationCode: async () => {
      throw new Error("Not used by contribution tests.");
    },
  };
  const auth = new AuthService(
    new TestAuthStore(),
    google,
    900,
    3600,
    ["admin@example.test"],
  );
  const service = new ContributionService(store, storage, catalog);
  const app = express();
  app.use(express.json());
  app.use("/api/v1", createContributionRouter(auth, service));
  const errors: ErrorRequestHandler = (error, _request, response, _next) => {
    if (error instanceof AuthError) {
      response.status(error.status).json({
        error: { code: error.code, message: error.message },
      });
      return;
    }
    response.status(500).json({ error: { message: "Internal error." } });
  };
  app.use(errors);
  return { app, store, directory };
};

const ticketFor = async (
  app: express.Express,
  token = CONTRIBUTOR_TOKEN,
  bytes = PDF,
  fileName = "notes.pdf",
  institutionId = INSTITUTION_ID,
) => {
  const created = await request(app)
    .post("/api/v1/uploads")
    .set("authorization", `Bearer ${token}`)
    .send({
      fileName,
      mimeType: "application/pdf",
      sizeBytes: bytes.length,
      institutionId,
    })
    .expect(201);
  return created.body as { uploadId: string; uploadUrl: string };
};

const upload = (
  app: express.Express,
  ticket: { uploadId: string; uploadUrl: string },
  token = CONTRIBUTOR_TOKEN,
  bytes = PDF,
) =>
  request(app)
    .put(ticket.uploadUrl)
    .set("authorization", `Bearer ${token}`)
    .set("content-type", "application/pdf")
    .send(bytes);

describe("contributor submissions and private PDF uploads", () => {
  it("rejects unauthenticated submission and upload-ticket requests", async (t) => {
    const { app, directory } = await fixture();
    t.after(() => rm(directory, { recursive: true, force: true }));
    await request(app).post("/api/v1/contributions").send({}).expect(401);
    await request(app).post("/api/v1/uploads").send({}).expect(401);
    await request(app)
      .post("/api/v1/uploads")
      .set("authorization", `Bearer ${STUDENT_TOKEN}`)
      .send({})
      .expect(403);
    await request(app)
      .get("/api/v1/me/contributions")
      .set("authorization", `Bearer ${STUDENT_TOKEN}`)
      .expect(403);
  });

  it("stores a valid PDF privately and persists an assigned contributor's pending submission", async (t) => {
    const { app, store, directory } = await fixture();
    t.after(() => rm(directory, { recursive: true, force: true }));
    const ticket = await ticketFor(app, CONTRIBUTOR_TOKEN, PDF, "..\\..\\private.pdf");
    await upload(app, ticket).expect(204);
    assert.deepEqual(await readdir(directory), [
      `${store.uploads.get(ticket.uploadId)?.storageId}.pdf`,
    ]);
    const submission = {
      uploadId: ticket.uploadId,
      title: "Course notes",
      courseId: COURSE_ID,
      type: "notes",
      format: "typed",
      rightsDeclaration: true,
      rightsBasis: "I created these notes.",
      contributorId: OTHER_CONTRIBUTOR_ID,
    };
    const submitted = await request(app)
      .post("/api/v1/contributions")
      .set("authorization", `Bearer ${CONTRIBUTOR_TOKEN}`)
      .send(submission)
      .expect(202);
    assert.equal(submitted.body.status, "pending");
    const retried = await request(app)
      .post("/api/v1/contributions")
      .set("authorization", `Bearer ${CONTRIBUTOR_TOKEN}`)
      .send(submission)
      .expect(202);
    assert.equal(retried.body.id, submitted.body.id);
    assert.equal(store.contributions.size, 1);
    assert.equal([...store.contributions.values()][0].contributorId, CONTRIBUTOR_ID);
    await request(app)
      .get(`/api/v1/me/contributions/${submitted.body.id}`)
      .set("authorization", `Bearer ${CONTRIBUTOR_TOKEN}`)
      .expect(200);
    await request(app)
      .get(`/api/v1/me/contributions/${submitted.body.id}`)
      .set("authorization", `Bearer ${OTHER_CONTRIBUTOR_TOKEN}`)
      .expect(404);
    await request(app)
      .get(`/api/v1/uploads/${ticket.uploadId}/content`)
      .set("authorization", `Bearer ${CONTRIBUTOR_TOKEN}`)
      .expect(404);
    const ownHistory = await request(app)
      .get("/api/v1/me/contributions")
      .set("authorization", `Bearer ${CONTRIBUTOR_TOKEN}`)
      .expect(200);
    assert.equal(ownHistory.body[0].title, "Course notes");
    const otherHistory = await request(app)
      .get("/api/v1/me/contributions")
      .set("authorization", `Bearer ${OTHER_CONTRIBUTOR_TOKEN}`)
      .expect(200);
    assert.deepEqual(otherHistory.body, []);
  });

  it("rejects unassigned institutions and courses mapped to another institution", async (t) => {
    const { app, directory } = await fixture();
    t.after(() => rm(directory, { recursive: true, force: true }));
    await request(app)
      .post("/api/v1/uploads")
      .set("authorization", `Bearer ${CONTRIBUTOR_TOKEN}`)
      .send({
        fileName: "cross-institution.pdf",
        mimeType: "application/pdf",
        sizeBytes: PDF.length,
        institutionId: "00000000-0000-4000-8000-000000000008",
      })
      .expect(403);

    const { app: crossCourseApp, directory: crossCourseDirectory } =
      await fixture(new CrossInstitutionCatalog());
    t.after(() => rm(crossCourseDirectory, { recursive: true, force: true }));
    const ticket = await ticketFor(crossCourseApp);
    await upload(crossCourseApp, ticket).expect(204);
    await request(crossCourseApp)
      .post("/api/v1/contributions")
      .set("authorization", `Bearer ${CONTRIBUTOR_TOKEN}`)
      .send({
        uploadId: ticket.uploadId,
        title: "Course notes",
        courseId: COURSE_ID,
        type: "notes",
        format: "typed",
        rightsDeclaration: true,
        rightsBasis: "I created these notes.",
      })
      .expect(403);
  });

  it("blocks uploads and submissions after an institution assignment is revoked", async (t) => {
    const { app, store, directory } = await fixture();
    t.after(() => rm(directory, { recursive: true, force: true }));
    const ticket = await ticketFor(app);
    await upload(app, ticket).expect(204);
    const pending = await ticketFor(app);
    store.assignments.delete(`${CONTRIBUTOR_ID}:${INSTITUTION_ID}`);

    await upload(app, pending).expect(403);
    await request(app)
      .post("/api/v1/uploads")
      .set("authorization", `Bearer ${CONTRIBUTOR_TOKEN}`)
      .send({
        fileName: "after-revocation.pdf",
        mimeType: "application/pdf",
        sizeBytes: PDF.length,
        institutionId: INSTITUTION_ID,
      })
      .expect(403);
    await request(app)
      .post("/api/v1/contributions")
      .set("authorization", `Bearer ${CONTRIBUTOR_TOKEN}`)
      .send({
        uploadId: ticket.uploadId,
        title: "Course notes",
        courseId: COURSE_ID,
        type: "notes",
        format: "typed",
        rightsDeclaration: true,
        rightsBasis: "I created these notes.",
      })
      .expect(403);
    assert.equal(store.contributions.size, 0);
  });

  it("does not persist submissions while the canonical catalogue is unavailable", async (t) => {
    const { app, store, directory } = await fixture(
      new UnavailableAcademicCatalog(),
    );
    t.after(() => rm(directory, { recursive: true, force: true }));
    const ticket = await ticketFor(app);
    await upload(app, ticket).expect(204);
    const blocked = await request(app)
      .post("/api/v1/contributions")
      .set("authorization", `Bearer ${CONTRIBUTOR_TOKEN}`)
      .send({
        uploadId: ticket.uploadId,
        title: "Course notes",
        courseId: "local-fixture-course-key",
        type: "notes",
        format: "typed",
        rightsDeclaration: true,
        rightsBasis: "I created these notes.",
      })
      .expect(503);
    assert.equal(blocked.body.error.code, "academic_catalog_unavailable");
    assert.equal(store.contributions.size, 0);
  });

  it("rejects invalid MIME type, malformed PDF and oversized declarations", async (t) => {
    const { app, directory } = await fixture();
    t.after(() => rm(directory, { recursive: true, force: true }));
    await request(app)
      .post("/api/v1/uploads")
      .set("authorization", `Bearer ${CONTRIBUTOR_TOKEN}`)
      .send({
        fileName: "large.pdf",
        mimeType: "application/pdf",
        sizeBytes: 20 * 1024 * 1024 + 1,
      })
      .expect(400);

    const ticket = await ticketFor(app);
    await request(app)
      .put(ticket.uploadUrl)
      .set("authorization", `Bearer ${CONTRIBUTOR_TOKEN}`)
      .set("content-type", "text/plain")
      .send(PDF)
      .expect(400);

    const shortTicket = await ticketFor(
      app,
      CONTRIBUTOR_TOKEN,
      Buffer.alloc(5),
    );
    await upload(app, shortTicket, CONTRIBUTOR_TOKEN, Buffer.alloc(6)).expect(413);

    const invalidTicket = await ticketFor(app, CONTRIBUTOR_TOKEN, Buffer.from("no pdf"));
    await upload(app, invalidTicket, CONTRIBUTOR_TOKEN, Buffer.from("no pdf")).expect(400);
  });

  it("rejects duplicate checksums and prevents another student using an upload ticket", async (t) => {
    const { app, directory } = await fixture();
    t.after(() => rm(directory, { recursive: true, force: true }));
    const first = await ticketFor(app);
    await upload(app, first).expect(204);
    const second = await ticketFor(app, OTHER_CONTRIBUTOR_TOKEN);
    await upload(app, second, CONTRIBUTOR_TOKEN).expect(404);
    await upload(app, second, OTHER_CONTRIBUTOR_TOKEN).expect(409);
  });

  it("rejects unauthorized moderation and reports the publication blocker to admins", async (t) => {
    const { app, directory } = await fixture();
    t.after(() => rm(directory, { recursive: true, force: true }));
    await request(app).get("/api/v1/admin/contributions").expect(401);
    await request(app)
      .get("/api/v1/admin/contributions")
      .set("authorization", `Bearer ${CONTRIBUTOR_TOKEN}`)
      .expect(403);
    const blocked = await request(app)
      .post("/api/v1/admin/contributions/00000000-0000-4000-8000-000000000010/reviews")
      .set("authorization", `Bearer ${ADMIN_TOKEN}`)
      .send({ decision: "approved", notes: "" })
      .expect(501);
    assert.equal(blocked.body.error.code, "publication_backend_unavailable");
  });
});
