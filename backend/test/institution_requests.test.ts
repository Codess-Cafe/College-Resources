import assert from "node:assert/strict";
import { describe, it } from "node:test";
import request from "supertest";
import { createApp } from "../src/app.js";
import { AuthError, invalidCredentials } from "../src/auth/errors.js";
import { AuthService } from "../src/auth/service.js";
import type {
  AccountIntent,
  AuthStore,
  GoogleIdentity,
  GoogleIdentityVerifier,
  StoredUser,
} from "../src/auth/types.js";
import type { ServerConfig } from "../src/config.js";
import type {
  Institution,
  InstitutionFields,
  InstitutionList,
  InstitutionStore,
} from "../src/institutions/types.js";
import type {
  AccessRequest,
  AccessRequestStatus,
  ContributorAssignment,
  ContributorPage,
  ContributorSummary,
  InstitutionAccessStore,
} from "../src/institution_access/types.js";
import type {
  CreateInstitutionRequestInput,
  InstitutionRequest,
  InstitutionRequestList,
  InstitutionRequestStatus,
  InstitutionRequestStore,
  ReviewInstitutionRequestInput,
} from "../src/institution_requests/types.js";
import { newId } from "../src/auth/token.js";

class MemoryAuthStore implements AuthStore {
  readonly users = new Map<string, StoredUser>();
  readonly sessions = new Map<
    string,
    {
      userId: string;
      accessTokenHash: string;
      refreshTokenHash: string;
      accessExpiresAt: Date;
      expiresAt: Date;
      revoked: boolean;
    }
  >();

  async findUserByGoogleSub(sub: string): Promise<StoredUser | null> {
    const user = this.users.get(sub);
    return user ? { ...user } : null;
  }

  async createGoogleUser(
    identity: GoogleIdentity,
    intent: AccountIntent,
  ): Promise<StoredUser> {
    const user: StoredUser = {
      id: newId(),
      email: identity.email,
      displayName: identity.name,
      avatarUrl: identity.picture,
      institutionId: null,
      role: intent,
      status: "active",
    };
    this.users.set(identity.sub, user);
    return { ...user };
  }

  async createSession(input: {
    id: string;
    userId: string;
    accessTokenHash: string;
    refreshTokenHash: string;
    accessExpiresAt: Date;
    expiresAt: Date;
  }): Promise<void> {
    this.sessions.set(input.refreshTokenHash, {
      userId: input.userId,
      accessTokenHash: input.accessTokenHash,
      refreshTokenHash: input.refreshTokenHash,
      accessExpiresAt: input.accessExpiresAt,
      expiresAt: input.expiresAt,
      revoked: false,
    });
  }

  async rotateSession(): Promise<StoredUser | null> {
    return null;
  }

  async findUserByAccessTokenHash(hash: string): Promise<StoredUser | null> {
    const session = [...this.sessions.values()].find(
      (candidate) =>
        candidate.accessTokenHash === hash &&
        !candidate.revoked &&
        candidate.accessExpiresAt > new Date() &&
        candidate.expiresAt > new Date(),
    );
    const user = session
      ? [...this.users.values()].find((item) => item.id === session.userId)
      : undefined;
    return user ? { ...user } : null;
  }

  async revokeSession(refreshTokenHash: string): Promise<void> {
    const session = this.sessions.get(refreshTokenHash);
    if (session) session.revoked = true;
  }
}

class FakeGoogleVerifier implements GoogleIdentityVerifier {
  readonly identities = new Map<string, GoogleIdentity>();

  async verifyIdToken(idToken: string): Promise<GoogleIdentity> {
    const identity = this.identities.get(idToken);
    if (!identity) throw invalidCredentials();
    return identity;
  }

  async exchangeAuthorizationCode(): Promise<GoogleIdentity> {
    throw invalidCredentials();
  }
}

class MemoryInstitutionStore implements InstitutionStore {
  readonly institutions = new Map<string, Institution>();

  async list(input: {
    search: string;
    page: number;
    pageSize: number;
    activeOnly?: boolean;
  }): Promise<InstitutionList> {
    const items = [...this.institutions.values()].filter(
      (item) => !input.activeOnly || item.isActive,
    );
    return {
      items: items.slice(0, input.pageSize),
      total: items.length,
      page: input.page,
      pageSize: input.pageSize,
    };
  }

  async get(id: string): Promise<Institution | null> {
    return this.institutions.get(id) ?? null;
  }

  async create(fields: Required<InstitutionFields>): Promise<Institution> {
    if (
      [...this.institutions.values()].some(
        (item) => item.slug.toLowerCase() === fields.slug.toLowerCase(),
      )
    ) {
      throw Object.assign(new Error("duplicate slug"), { code: "23505" });
    }
    const now = new Date().toISOString();
    const institution: Institution = {
      id: newId(),
      ...fields,
      isActive: true,
      createdAt: now,
      updatedAt: now,
    };
    this.institutions.set(institution.id, institution);
    return institution;
  }

  async update(): Promise<Institution | null> {
    return null;
  }

  async setActive(): Promise<Institution | null> {
    return null;
  }
}

class EmptyAccessStore implements InstitutionAccessStore {
  async listRequestsForContributor(): Promise<AccessRequest[]> {
    return [];
  }
  async listAssignmentsForContributor(): Promise<ContributorAssignment[]> {
    return [];
  }
  async submitRequest(): Promise<AccessRequest> {
    throw new Error("unused");
  }
  async listRequests(_input: {
    status: AccessRequestStatus;
    search: string;
    page: number;
    pageSize: number;
  }) {
    return { items: [], total: 0, page: 1, pageSize: 20 };
  }
  async decideRequest(): Promise<{
    request: AccessRequest;
    assignment: ContributorAssignment | null;
  }> {
    throw new Error("unused");
  }
  async listContributors(): Promise<ContributorPage> {
    return { items: [], total: 0, page: 1, pageSize: 20 };
  }
  async getContributor(): Promise<ContributorSummary | null> {
    return null;
  }
  async revokeAssignment(): Promise<ContributorAssignment | null> {
    return null;
  }
}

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

class MemoryInstitutionRequestStore implements InstitutionRequestStore {
  readonly requests = new Map<string, InstitutionRequest>();

  constructor(
    private readonly users: MemoryAuthStore,
    private readonly institutions: MemoryInstitutionStore,
  ) {}

  private normalize(value: string): string {
    return value.trim().toLowerCase();
  }

  async create(
    input: CreateInstitutionRequestInput,
  ): Promise<InstitutionRequest> {
    const duplicate = [...this.requests.values()].find(
      (item) =>
        item.studentUserId === input.studentUserId &&
        (item.status === "pending" || item.status === "in_review") &&
        this.normalize(item.collegeName) === this.normalize(input.collegeName) &&
        this.normalize(item.branchName) === this.normalize(input.branchName) &&
        item.semester === input.semester &&
        this.normalize(item.subjectName ?? "") ===
          this.normalize(input.subjectName ?? ""),
    );
    if (duplicate) {
      throw new AuthError(
        409,
        "duplicate_institution_request",
        "You already have an active request for this college, branch, semester, and subject.",
      );
    }

    const pendingCount = [...this.requests.values()].filter(
      (item) =>
        item.studentUserId === input.studentUserId && item.status === "pending",
    ).length;
    if (pendingCount >= 5) {
      throw new AuthError(
        409,
        "pending_request_limit_reached",
        "You already have 5 pending requests waiting for review.",
      );
    }

    const now = new Date().toISOString();
    const record: InstitutionRequest = {
      id: newId(),
      studentUserId: input.studentUserId,
      studentName: input.studentName,
      studentEmail: input.studentEmail,
      collegeName: input.collegeName,
      branchName: input.branchName,
      semester: input.semester,
      subjectName: input.subjectName,
      status: "pending",
      reviewNotes: null,
      linkedInstitutionId: null,
      linkedInstitution: null,
      duplicateOfRequestId: null,
      reviewedBy: null,
      reviewerName: null,
      reviewedAt: null,
      createdAt: now,
      updatedAt: now,
    };
    this.requests.set(record.id, record);
    return { ...record };
  }

  async list(input: {
    status: InstitutionRequestStatus | "all";
    search: string;
    page: number;
    pageSize: number;
  }): Promise<InstitutionRequestList> {
    const term = input.search.toLowerCase();
    const matches = [...this.requests.values()]
      .filter((item) => input.status === "all" || item.status === input.status)
      .filter(
        (item) =>
          !term ||
          [
            item.collegeName,
            item.branchName,
            item.studentName,
            item.studentEmail,
            item.subjectName ?? "",
          ].some((value) => value.toLowerCase().includes(term)),
      )
      .sort((a, b) => b.createdAt.localeCompare(a.createdAt));
    const start = (input.page - 1) * input.pageSize;
    return {
      items: matches.slice(start, start + input.pageSize),
      total: matches.length,
      page: input.page,
      pageSize: input.pageSize,
    };
  }

  async get(id: string): Promise<InstitutionRequest | null> {
    return this.requests.get(id) ?? null;
  }

  async review(input: ReviewInstitutionRequestInput): Promise<{
    request: InstitutionRequest;
    createdInstitution?: Institution;
  }> {
    const current = this.requests.get(input.requestId);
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

    let createdInstitution: Institution | undefined;
    let linkedInstitution = current.linkedInstitution;
    let linkedInstitutionId = input.linkedInstitutionId;

    if (input.status === "added") {
      if (input.newInstitution) {
        createdInstitution = await this.institutions.create(
          input.newInstitution,
        );
        linkedInstitutionId = createdInstitution.id;
        linkedInstitution = {
          id: createdInstitution.id,
          name: createdInstitution.name,
          shortName: createdInstitution.shortName,
          slug: createdInstitution.slug,
          isActive: createdInstitution.isActive,
        };
      } else {
        const existing = linkedInstitutionId
          ? this.institutions.institutions.get(linkedInstitutionId)
          : undefined;
        if (!existing || !existing.isActive) {
          throw new AuthError(
            404,
            "institution_not_found",
            "Active institution not found.",
          );
        }
        linkedInstitution = {
          id: existing.id,
          name: existing.name,
          shortName: existing.shortName,
          slug: existing.slug,
          isActive: existing.isActive,
        };
      }
    } else {
      linkedInstitutionId = null;
      linkedInstitution = null;
    }

    let duplicateOfRequestId = input.duplicateOfRequestId;
    if (input.status === "duplicate" && duplicateOfRequestId) {
      if (!this.requests.has(duplicateOfRequestId)) {
        throw new AuthError(
          404,
          "duplicate_request_not_found",
          "Referenced duplicate request not found.",
        );
      }
    } else if (input.status !== "duplicate") {
      duplicateOfRequestId = null;
    }

    const reviewer = [...this.users.users.values()].find(
      (item) => item.id === input.reviewerId,
    );
    const now = new Date().toISOString();
    const updated: InstitutionRequest = {
      ...current,
      status: input.status,
      reviewNotes: input.reviewNotes ?? current.reviewNotes,
      linkedInstitutionId,
      linkedInstitution,
      duplicateOfRequestId,
      reviewedBy: input.reviewerId,
      reviewerName: reviewer?.displayName ?? null,
      reviewedAt: now,
      updatedAt: now,
    };
    this.requests.set(updated.id, updated);
    return { request: { ...updated }, createdInstitution };
  }
}

const config: ServerConfig = {
  nodeEnv: "test",
  port: 8080,
  databaseUrl: "postgres://unused",
  googleClientIds: ["test-client"],
  googleClientSecret: "",
  adminEmailAllowlist: ["admin@example.com"],
  allowedRedirectUris: [],
  frontendOrigins: ["http://localhost:7357"],
  accessTtlSeconds: 900,
  refreshTtlSeconds: 3600,
  authCookieName: "study_hub_refresh",
  authCookieSameSite: "lax",
};

const setup = async () => {
  const users = new MemoryAuthStore();
  const institutions = new MemoryInstitutionStore();
  const requests = new MemoryInstitutionRequestStore(users, institutions);
  const google = new FakeGoogleVerifier();
  google.identities.set("student-1", {
    sub: "sub-student-1",
    email: "student1@example.edu",
    name: "Alice Student",
    picture: null,
  });
  google.identities.set("student-2", {
    sub: "sub-student-2",
    email: "student2@example.edu",
    name: "Bob Student",
    picture: null,
  });
  google.identities.set("admin-1", {
    sub: "sub-admin-1",
    email: "admin@example.com",
    name: "Platform Admin",
    picture: null,
  });
  const contributorId = newId();
  users.users.set("sub-contributor-1", {
    id: contributorId,
    email: "contrib@example.edu",
    displayName: "Contrib User",
    avatarUrl: null,
    institutionId: null,
    role: "contributor",
    status: "active",
  });
  google.identities.set("contrib-1", {
    sub: "sub-contributor-1",
    email: "contrib@example.edu",
    name: "Contrib User",
    picture: null,
  });

  const auth = new AuthService(
    users,
    google,
    900,
    3600,
    config.adminEmailAllowlist,
  );
  const app = createApp(
    auth,
    config,
    institutions,
    new EmptyAccessStore(),
    undefined,
    undefined,
    requests,
  );

  const student1 = await auth.signInWithIdToken("student-1", "user");
  const student2 = await auth.signInWithIdToken("student-2", "user");
  const contributor = await auth.signInWithIdToken("contrib-1", "contributor");
  const admin = await auth.signInWithIdToken("admin-1", "admin");

  return { app, users, institutions, requests, student1, student2, contributor, admin };
};

describe("student institution requests and admin review", () => {
  it("allows an authenticated student to submit and ignores spoofed identity", async () => {
    const { app, student1 } = await setup();
    const res = await request(app)
      .post("/api/v1/institution-requests")
      .set("Authorization", `Bearer ${student1.accessToken}`)
      .send({
        collegeName: "  Example   University  ",
        branchName: " Computer Science ",
        semester: 3,
        subjectName: "  Data Structures ",
        studentUserId: "00000000-0000-4000-8000-000000000000",
        studentName: "Fake Name",
        studentEmail: "fake@evil.example",
      });

    assert.equal(res.status, 201);
    assert.equal(res.body.studentUserId, student1.user.id);
    assert.equal(res.body.studentName, "Alice Student");
    assert.equal(res.body.studentEmail, "student1@example.edu");
    assert.equal(res.body.collegeName, "Example University");
    assert.equal(res.body.branchName, "Computer Science");
    assert.equal(res.body.semester, 3);
    assert.equal(res.body.subjectName, "Data Structures");
    assert.equal(res.body.status, "pending");
    assert.equal(res.body.reviewedBy, null);
  });

  it("rejects unauthenticated, contributor, and admin submissions", async () => {
    const { app, contributor, admin } = await setup();
    const payload = {
      collegeName: "Example University",
      branchName: "Computer Science",
      semester: 2,
    };

    const guest = await request(app)
      .post("/api/v1/institution-requests")
      .send(payload);
    assert.equal(guest.status, 401);

    const contribRes = await request(app)
      .post("/api/v1/institution-requests")
      .set("Authorization", `Bearer ${contributor.accessToken}`)
      .send(payload);
    assert.equal(contribRes.status, 403);

    const adminRes = await request(app)
      .post("/api/v1/institution-requests")
      .set("Authorization", `Bearer ${admin.accessToken}`)
      .send(payload);
    assert.equal(adminRes.status, 403);
  });

  it("validates college, branch, semester, and optional subject fields", async () => {
    const { app, student1 } = await setup();
    const headers = { Authorization: `Bearer ${student1.accessToken}` };

    for (const body of [
      { collegeName: "A", branchName: "CSE", semester: 1 },
      { collegeName: "Valid College", branchName: " ", semester: 1 },
      { collegeName: "Valid College", branchName: "CSE", semester: 0 },
      { collegeName: "Valid College", branchName: "CSE", semester: 9 },
      { collegeName: "Valid College", branchName: "CSE", semester: 2.5 },
      { collegeName: "Valid College", branchName: "CSE", semester: 2, subjectName: "X" },
    ]) {
      const res = await request(app)
        .post("/api/v1/institution-requests")
        .set(headers)
        .send(body);
      assert.equal(res.status, 400);
    }
  });

  it("rejects duplicate active requests per student but allows other students", async () => {
    const { app, student1, student2 } = await setup();
    const payload = {
      collegeName: "Demand University",
      branchName: "Electrical",
      semester: 4,
    };

    await request(app)
      .post("/api/v1/institution-requests")
      .set("Authorization", `Bearer ${student1.accessToken}`)
      .send(payload)
      .expect(201);

    const dup = await request(app)
      .post("/api/v1/institution-requests")
      .set("Authorization", `Bearer ${student1.accessToken}`)
      .send({ ...payload, collegeName: "  demand university " });
    assert.equal(dup.status, 409);
    assert.equal(dup.body.error.code, "duplicate_institution_request");

    const other = await request(app)
      .post("/api/v1/institution-requests")
      .set("Authorization", `Bearer ${student2.accessToken}`)
      .send(payload);
    assert.equal(other.status, 201);
  });

  it("enforces the five-pending-request limit per student", async () => {
    const { app, student1, student2 } = await setup();
    for (let i = 1; i <= 5; i++) {
      await request(app)
        .post("/api/v1/institution-requests")
        .set("Authorization", `Bearer ${student1.accessToken}`)
        .send({ collegeName: `College ${i}`, branchName: "CSE", semester: 1 })
        .expect(201);
    }

    const sixth = await request(app)
      .post("/api/v1/institution-requests")
      .set("Authorization", `Bearer ${student1.accessToken}`)
      .send({ collegeName: "College 6", branchName: "CSE", semester: 1 });
    assert.equal(sixth.status, 409);
    assert.equal(sixth.body.error.code, "pending_request_limit_reached");

    await request(app)
      .post("/api/v1/institution-requests")
      .set("Authorization", `Bearer ${student2.accessToken}`)
      .send({ collegeName: "College 6", branchName: "CSE", semester: 1 })
      .expect(201);
  });

  it("protects admin listing, detail, and review endpoints and supports search/filter", async () => {
    const { app, student1, contributor, admin } = await setup();
    const created = await request(app)
      .post("/api/v1/institution-requests")
      .set("Authorization", `Bearer ${student1.accessToken}`)
      .send({ collegeName: "Searchable Tech", branchName: "AI", semester: 5 })
      .expect(201);

    assert.equal((await request(app).get("/api/v1/admin/institution-requests")).status, 401);
    assert.equal(
      (
        await request(app)
          .get("/api/v1/admin/institution-requests")
          .set("Authorization", `Bearer ${student1.accessToken}`)
      ).status,
      403,
    );
    assert.equal(
      (
        await request(app)
          .get("/api/v1/admin/institution-requests")
          .set("Authorization", `Bearer ${contributor.accessToken}`)
      ).status,
      403,
    );
    assert.equal(
      (
        await request(app)
          .patch(`/api/v1/admin/institution-requests/${created.body.id}`)
          .set("Authorization", `Bearer ${student1.accessToken}`)
          .send({ status: "in_review" })
      ).status,
      403,
    );

    const byEmail = await request(app)
      .get("/api/v1/admin/institution-requests?status=pending&search=student1@example.edu")
      .set("Authorization", `Bearer ${admin.accessToken}`)
      .expect(200);
    assert.equal(byEmail.body.total, 1);
    assert.equal(byEmail.body.items[0].collegeName, "Searchable Tech");
  });

  it("supports transitions, linking existing institution, creating new institution, rollback on conflict, and duplicate refs", async () => {
    const { app, student1, student2, admin, institutions } = await setup();
    const adminHeaders = { Authorization: `Bearer ${admin.accessToken}` };

    const existingInst = await institutions.create({
      name: "Existing Institute",
      shortName: "EI",
      slug: "existing-institute",
      websiteUrl: "https://existing.example.edu",
    });

    const req1 = await request(app)
      .post("/api/v1/institution-requests")
      .set("Authorization", `Bearer ${student1.accessToken}`)
      .send({ collegeName: "Existing Institute", branchName: "CSE", semester: 2 })
      .expect(201);

    const req2 = await request(app)
      .post("/api/v1/institution-requests")
      .set("Authorization", `Bearer ${student2.accessToken}`)
      .send({ collegeName: "Brand New Tech", branchName: "ME", semester: 3 })
      .expect(201);

    const req3 = await request(app)
      .post("/api/v1/institution-requests")
      .set("Authorization", `Bearer ${student2.accessToken}`)
      .send({ collegeName: "Duplicate Tech", branchName: "CE", semester: 1 })
      .expect(201);

    // pending -> in_review
    const inReview = await request(app)
      .patch(`/api/v1/admin/institution-requests/${req1.body.id}`)
      .set(adminHeaders)
      .send({ status: "in_review", reviewNotes: "Checking accreditation." })
      .expect(200);
    assert.equal(inReview.body.request.status, "in_review");
    assert.equal(inReview.body.request.reviewedBy, admin.user.id);
    assert.equal(inReview.body.request.reviewerName, "Platform Admin");
    assert.ok(inReview.body.request.reviewedAt);

    // added requires linkedInstitutionId or newInstitution
    const missingLink = await request(app)
      .patch(`/api/v1/admin/institution-requests/${req1.body.id}`)
      .set(adminHeaders)
      .send({ status: "added" });
    assert.equal(missingLink.status, 400);

    // link existing institution
    const addedExisting = await request(app)
      .patch(`/api/v1/admin/institution-requests/${req1.body.id}`)
      .set(adminHeaders)
      .send({ status: "added", linkedInstitutionId: existingInst.id })
      .expect(200);
    assert.equal(addedExisting.body.request.status, "added");
    assert.equal(addedExisting.body.request.linkedInstitutionId, existingInst.id);
    assert.equal(addedExisting.body.request.linkedInstitution.slug, "existing-institute");

    // terminal state cannot transition further
    const invalidTransition = await request(app)
      .patch(`/api/v1/admin/institution-requests/${req1.body.id}`)
      .set(adminHeaders)
      .send({ status: "rejected" });
    assert.equal(invalidTransition.status, 409);

    // create new institution with duplicate slug fails safely without changing request
    const slugConflict = await request(app)
      .patch(`/api/v1/admin/institution-requests/${req2.body.id}`)
      .set(adminHeaders)
      .send({
        status: "added",
        newInstitution: {
          name: "Another Existing",
          shortName: "AE",
          slug: "existing-institute",
          websiteUrl: "https://another.example.edu",
        },
      });
    assert.equal(slugConflict.status, 409);
    const stillPending = await request(app)
      .get(`/api/v1/admin/institution-requests/${req2.body.id}`)
      .set(adminHeaders)
      .expect(200);
    assert.equal(stillPending.body.status, "pending");

    // create new institution and link atomically
    const addedNew = await request(app)
      .patch(`/api/v1/admin/institution-requests/${req2.body.id}`)
      .set(adminHeaders)
      .send({
        status: "added",
        reviewNotes: "Created and linked.",
        newInstitution: {
          name: "Brand New Tech University",
          shortName: "BNTU",
          slug: "bntu",
          websiteUrl: "https://bntu.example.edu",
        },
      })
      .expect(200);
    assert.equal(addedNew.body.request.status, "added");
    assert.equal(addedNew.body.createdInstitution.slug, "bntu");
    assert.equal(
      addedNew.body.request.linkedInstitutionId,
      addedNew.body.createdInstitution.id,
    );

    // self duplicate rejected
    const selfDup = await request(app)
      .patch(`/api/v1/admin/institution-requests/${req3.body.id}`)
      .set(adminHeaders)
      .send({ status: "duplicate", duplicateOfRequestId: req3.body.id });
    assert.equal(selfDup.status, 400);

    // mark duplicate referencing req2
    const markedDup = await request(app)
      .patch(`/api/v1/admin/institution-requests/${req3.body.id}`)
      .set(adminHeaders)
      .send({
        status: "duplicate",
        duplicateOfRequestId: req2.body.id,
        reviewNotes: "Same college request.",
      })
      .expect(200);
    assert.equal(markedDup.body.request.status, "duplicate");
    assert.equal(markedDup.body.request.duplicateOfRequestId, req2.body.id);
  });
});
