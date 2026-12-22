import assert from "node:assert/strict";
import { describe, it } from "node:test";
import request from "supertest";
import { createApp } from "../src/app.js";
import { AuthError, invalidCredentials } from "../src/auth/errors.js";
import { AuthService } from "../src/auth/service.js";
import { hashToken } from "../src/auth/token.js";
import type {
  AccountIntent,
  AuthStore,
  GoogleIdentity,
  GoogleIdentityVerifier,
  StoredUser,
} from "../src/auth/types.js";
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
import type { ServerConfig } from "../src/config.js";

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
      id: `00000000-0000-4000-8000-${String(this.users.size + 1).padStart(12, "0")}`,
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

  async setContributorRole(userId: string): Promise<StoredUser> {
    const entry = [...this.users.entries()].find(
      ([, user]) => user.id === userId,
    );
    assert.ok(entry);
    entry[1].role = "contributor";
    return { ...entry[1] };
  }

  async setAdminRole(
    userId: string,
    verifiedEmail: string,
  ): Promise<StoredUser> {
    const entry = [...this.users.entries()].find(
      ([, user]) => user.id === userId,
    );
    assert.ok(entry);
    entry[1].role = "admin";
    entry[1].email = verifiedEmail;
    return { ...entry[1] };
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

  async rotateSession(input: {
    refreshTokenHash: string;
    accessTokenHash: string;
    nextRefreshTokenHash: string;
    accessExpiresAt: Date;
  }): Promise<StoredUser | null> {
    const session = this.sessions.get(input.refreshTokenHash);
    if (!session || session.revoked || session.expiresAt <= new Date()) {
      return null;
    }
    this.sessions.delete(input.refreshTokenHash);
    const user = [...this.users.values()].find(
      (candidate) => session.userId === candidate.id,
    );
    if (!user || user.status !== "active") return null;
    this.sessions.set(input.nextRefreshTokenHash, {
      ...session,
      accessTokenHash: input.accessTokenHash,
      refreshTokenHash: input.nextRefreshTokenHash,
      accessExpiresAt: input.accessExpiresAt,
    });
    return { ...user };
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
      ? [...this.users.values()].find(
          (candidate) => candidate.id === session.userId,
        )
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
    const search = input.search.toLowerCase();
    const matches = [...this.institutions.values()]
      .filter((institution) => !input.activeOnly || institution.isActive)
      .filter(
        (institution) =>
          !search ||
          [institution.name, institution.shortName, institution.slug].some(
            (value) => value.toLowerCase().includes(search),
          ),
      )
      .sort((a, b) => a.name.localeCompare(b.name));
    const start = (input.page - 1) * input.pageSize;
    return {
      items: matches.slice(start, start + input.pageSize),
      total: matches.length,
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
        (institution) => institution.slug === fields.slug,
      )
    ) {
      throw Object.assign(new Error("duplicate slug"), { code: "23505" });
    }
    const now = new Date().toISOString();
    const institution: Institution = {
      id: `00000000-0000-4000-8000-${String(this.institutions.size + 1).padStart(12, "0")}`,
      ...fields,
      isActive: true,
      createdAt: now,
      updatedAt: now,
    };
    this.institutions.set(institution.id, institution);
    return institution;
  }

  async update(
    id: string,
    fields: InstitutionFields,
  ): Promise<Institution | null> {
    const existing = this.institutions.get(id);
    if (!existing) return null;
    if (
      fields.slug &&
      [...this.institutions.values()].some(
        (institution) =>
          institution.id !== id && institution.slug === fields.slug,
      )
    ) {
      throw Object.assign(new Error("duplicate slug"), { code: "23505" });
    }
    const updated = {
      ...existing,
      ...fields,
      updatedAt: new Date().toISOString(),
    };
    this.institutions.set(id, updated);
    return updated;
  }

  async setActive(id: string, isActive: boolean): Promise<Institution | null> {
    const existing = this.institutions.get(id);
    if (!existing) return null;
    const updated = {
      ...existing,
      isActive,
      updatedAt: new Date().toISOString(),
    };
    this.institutions.set(id, updated);
    return updated;
  }
}

class MemoryInstitutionAccessStore implements InstitutionAccessStore {
  readonly requests = new Map<string, AccessRequest>();
  readonly assignments = new Map<string, ContributorAssignment>();

  constructor(
    private readonly users: MemoryAuthStore,
    private readonly institutions: MemoryInstitutionStore,
  ) {}

  private user(userId: string): StoredUser {
    const user = [...this.users.users.values()].find(
      (item) => item.id === userId,
    );
    assert.ok(user);
    return user;
  }

  async listRequestsForContributor(
    contributorId: string,
  ): Promise<AccessRequest[]> {
    return [...this.requests.values()]
      .filter((item) => item.contributorId === contributorId)
      .sort((a, b) => b.requestedAt.localeCompare(a.requestedAt));
  }

  async listAssignmentsForContributor(
    contributorId: string,
  ): Promise<ContributorAssignment[]> {
    return [...this.assignments.values()].filter(
      (item) =>
        item.contributorId === contributorId && item.status === "active",
    );
  }

  async submitRequest(
    contributorId: string,
    institutionId: string,
  ): Promise<AccessRequest> {
    const institution = this.institutions.institutions.get(institutionId);
    if (!institution?.isActive) {
      throw new AuthError(
        404,
        "active_institution_not_found",
        "Active institute not found.",
      );
    }
    if (
      [...this.assignments.values()].some(
        (item) =>
          item.contributorId === contributorId &&
          item.institution.id === institutionId &&
          item.status === "active",
      )
    ) {
      throw new AuthError(409, "already_assigned", "Already assigned.");
    }
    if (
      [...this.requests.values()].some(
        (item) =>
          item.contributorId === contributorId &&
          item.institution.id === institutionId &&
          item.status === "pending",
      )
    ) {
      throw Object.assign(new Error("pending request exists"), {
        code: "23505",
      });
    }
    const contributor = this.user(contributorId);
    const record: AccessRequest = {
      id: `00000000-0000-4000-8000-${String(this.requests.size + 1).padStart(12, "0")}`,
      contributorId,
      contributorName: contributor.displayName,
      contributorEmail: contributor.email,
      institution: {
        id: institution.id,
        name: institution.name,
        shortName: institution.shortName,
        slug: institution.slug,
      },
      status: "pending",
      requestedAt: new Date().toISOString(),
      reviewNotes: null,
      reviewedBy: null,
      reviewedAt: null,
    };
    this.requests.set(record.id, record);
    return record;
  }

  async listRequests(input: {
    status: AccessRequestStatus;
    search: string;
    page: number;
    pageSize: number;
  }): Promise<{
    items: AccessRequest[];
    total: number;
    page: number;
    pageSize: number;
  }> {
    const term = input.search.toLowerCase();
    const matches = [...this.requests.values()].filter(
      (item) =>
        item.status === input.status &&
        `${item.contributorName} ${item.contributorEmail} ${item.institution.name}`
          .toLowerCase()
          .includes(term),
    );
    const start = (input.page - 1) * input.pageSize;
    return {
      items: matches.slice(start, start + input.pageSize),
      total: matches.length,
      page: input.page,
      pageSize: input.pageSize,
    };
  }

  async decideRequest(input: {
    requestId: string;
    reviewerId: string;
    decision: Exclude<AccessRequestStatus, "pending">;
    reviewNotes: string | null;
  }): Promise<{
    request: AccessRequest;
    assignment: ContributorAssignment | null;
  }> {
    const current = this.requests.get(input.requestId);
    if (!current)
      throw new AuthError(404, "request_not_found", "Request not found.");
    if (current.status !== "pending") {
      throw new AuthError(409, "request_already_reviewed", "Already reviewed.");
    }
    if (current.contributorId === input.reviewerId) {
      throw new AuthError(
        403,
        "self_review_denied",
        "Cannot review own request.",
      );
    }
    const request: AccessRequest = {
      ...current,
      status: input.decision,
      reviewNotes: input.reviewNotes,
      reviewedBy: input.reviewerId,
      reviewedAt: new Date().toISOString(),
    };
    this.requests.set(request.id, request);
    if (input.decision === "rejected") return { request, assignment: null };
    if (
      [...this.assignments.values()].some(
        (item) =>
          item.contributorId === request.contributorId &&
          item.institution.id === request.institution.id &&
          item.status === "active",
      )
    ) {
      throw Object.assign(new Error("active assignment exists"), {
        code: "23505",
      });
    }
    const assignment: ContributorAssignment = {
      id: `10000000-0000-4000-8000-${String(this.assignments.size + 1).padStart(12, "0")}`,
      contributorId: request.contributorId,
      institution: request.institution,
      accessRequestId: request.id,
      status: "active",
      assignedBy: input.reviewerId,
      assignedAt: new Date().toISOString(),
      revokedBy: null,
      revokedAt: null,
    };
    this.assignments.set(assignment.id, assignment);
    return { request, assignment };
  }

  private summary(user: StoredUser): ContributorSummary {
    return {
      id: user.id,
      email: user.email,
      displayName: user.displayName,
      avatarUrl: user.avatarUrl,
      createdAt: new Date().toISOString(),
      assignments: [...this.assignments.values()].filter(
        (assignment) =>
          assignment.contributorId === user.id &&
          assignment.status === "active",
      ),
    };
  }

  async listContributors(input: {
    search: string;
    page: number;
    pageSize: number;
  }): Promise<ContributorPage> {
    const term = input.search.toLowerCase();
    const matches = [...this.users.users.values()].filter(
      (user) =>
        user.role === "contributor" &&
        `${user.displayName} ${user.email}`.toLowerCase().includes(term),
    );
    const start = (input.page - 1) * input.pageSize;
    return {
      items: matches
        .slice(start, start + input.pageSize)
        .map((user) => this.summary(user)),
      total: matches.length,
      page: input.page,
      pageSize: input.pageSize,
    };
  }

  async getContributor(id: string): Promise<ContributorSummary | null> {
    const user = [...this.users.users.values()].find(
      (item) => item.id === id && item.role === "contributor",
    );
    return user ? this.summary(user) : null;
  }

  async revokeAssignment(input: {
    assignmentId: string;
    reviewerId: string;
  }): Promise<ContributorAssignment | null> {
    const current = this.assignments.get(input.assignmentId);
    if (!current || current.status !== "active") return null;
    const revoked = {
      ...current,
      status: "revoked" as const,
      revokedBy: input.reviewerId,
      revokedAt: new Date().toISOString(),
    };
    this.assignments.set(revoked.id, revoked);
    return revoked;
  }
}

const config: ServerConfig = {
  nodeEnv: "test",
  port: 8080,
  databaseUrl: "postgres://unused",
  googleClientIds: ["test-client"],
  googleClientSecret: "",
  adminEmailAllowlist: ["dk80655@gmail.com"],
  allowedRedirectUris: [],
  frontendOrigins: ["https://study.example"],
  accessTtlSeconds: 900,
  refreshTtlSeconds: 3600,
  authCookieName: "study_hub_refresh",
  authCookieSameSite: "lax",
};

const fixture = () => {
  const store = new MemoryAuthStore();
  const institutionStore = new MemoryInstitutionStore();
  const accessStore = new MemoryInstitutionAccessStore(store, institutionStore);
  const google = new FakeGoogleVerifier();
  const auth = new AuthService(
    store,
    google,
    900,
    3600,
    config.adminEmailAllowlist,
  );
  google.identities.set("new-google-id-token", {
    sub: "google-sub-123",
    email: "student@example.com",
    name: "Study Student",
    picture: null,
  });
  google.identities.set("returning-google-id-token", {
    sub: "google-sub-123",
    email: "updated-student@example.com",
    name: "Updated Name",
    picture: null,
  });
  google.identities.set("authorized-admin-id-token", {
    sub: "google-admin-sub",
    email: "DK80655@gmail.com",
    name: "Study Hub Admin",
    picture: null,
  });
  google.identities.set("second-google-id-token", {
    sub: "second-google-sub",
    email: "contributor2@example.com",
    name: "Second Contributor",
    picture: null,
  });
  return { store, google, auth, institutionStore, accessStore };
};

const createTestApp = (
  auth: AuthService,
  institutionStore = new MemoryInstitutionStore(),
  accessStore = new MemoryInstitutionAccessStore(
    new MemoryAuthStore(),
    institutionStore,
  ),
) => {
  return createApp(auth, config, institutionStore, accessStore);
};

describe("student Google authentication", () => {
  it("creates a student account and issues a session for a new subject", async () => {
    const { store, auth } = fixture();
    const session = await auth.signInWithIdToken(
      "new-google-id-token",
      "user",
    );
    assert.equal(session.user.role, "user");
    assert.equal(store.users.size, 1);
    assert.equal(store.sessions.size, 1);
  });

  it("returns the same account for a returning Google subject", async () => {
    const { store, auth } = fixture();
    const first = await auth.signInWithIdToken(
      "new-google-id-token",
      "user",
    );
    const second = await auth.signInWithIdToken(
      "returning-google-id-token",
      "user",
    );
    assert.equal(first.user.id, second.user.id);
    assert.equal(second.user.email, "student@example.com");
    assert.equal(store.users.size, 1);
  });

  it("rejects an invalid or expired Google token", async () => {
    const { auth } = fixture();
    await assert.rejects(
      auth.signInWithIdToken("invalid-token", "user"),
      (error: unknown) => error instanceof AuthError && error.status === 401,
    );
  });

  it("does not allow a Google account with an admin role into this flow", async () => {
    const { store, auth } = fixture();
    store.users.set("google-sub-123", {
      id: "admin-user",
      email: "admin@example.com",
      displayName: "Admin",
      avatarUrl: null,
      institutionId: null,
      role: "admin",
      status: "active",
    });
    await assert.rejects(
      auth.signInWithIdToken("new-google-id-token", "user"),
      (error: unknown) => error instanceof AuthError && error.status === 403,
    );
    assert.equal(store.sessions.size, 0);
  });

  it("refreshes and revokes an application session", async () => {
    const { auth } = fixture();
    const initial = await auth.signInWithIdToken(
      "new-google-id-token",
      "user",
    );
    const refreshed = await auth.refresh(initial.refreshToken);
    assert.notEqual(refreshed.refreshToken, initial.refreshToken);
    await assert.rejects(
      auth.authenticateAccessToken(initial.accessToken),
      (error: unknown) => error instanceof AuthError && error.status === 401,
    );
    await auth.authenticateAccessToken(refreshed.accessToken);
    await auth.logout(refreshed.refreshToken);
    await assert.rejects(
      auth.refresh(refreshed.refreshToken),
      (error: unknown) => error instanceof AuthError && error.status === 401,
    );
    await assert.rejects(
      auth.authenticateAccessToken(refreshed.accessToken),
      (error: unknown) => error instanceof AuthError && error.status === 401,
    );
  });

  it("rejects an expired application refresh session", async () => {
    const { store, auth } = fixture();
    const session = await auth.signInWithIdToken(
      "new-google-id-token",
      "user",
    );
    const stored = store.sessions.get(hashToken(session.refreshToken));
    assert.ok(stored);
    stored.expiresAt = new Date(Date.now() - 1000);
    await assert.rejects(
      auth.refresh(session.refreshToken),
      (error: unknown) => error instanceof AuthError && error.status === 401,
    );
  });

  it("requires a valid backend session for the protected profile route", async () => {
    const { auth, institutionStore } = fixture();
    const app = createTestApp(auth, institutionStore);
    const unauthenticated = await request(app).get("/api/v1/me");
    assert.equal(unauthenticated.status, 401);

    const session = await auth.signInWithIdToken(
      "new-google-id-token",
      "user",
    );
    const response = await request(app)
      .get("/api/v1/me")
      .set("Authorization", `Bearer ${session.accessToken}`);
    assert.equal(response.status, 200);
    assert.equal(response.body.role, "user");
  });

  it("uses an HttpOnly refresh cookie for web and omits the token from JSON", async () => {
    const { auth, institutionStore } = fixture();
    const app = createTestApp(auth, institutionStore);
    const response = await request(app)
      .post("/api/v1/auth/google")
      .set("Origin", "https://study.example")
      .send({
        idToken: "new-google-id-token",
        accountIntent: "user",
      });
    assert.equal(response.status, 200);
    assert.equal(response.body.refreshToken, undefined);
    assert.match(response.headers["set-cookie"][0], /HttpOnly/i);
    assert.equal(response.headers["cache-control"], "no-store");
  });

  it("does not grant admin to an email outside the backend allowlist", async () => {
    const { auth, store, institutionStore } = fixture();
    const response = await request(createTestApp(auth, institutionStore))
      .post("/api/v1/auth/google")
      .send({ idToken: "new-google-id-token", accountIntent: "admin" });
    assert.equal(response.status, 403);
    assert.equal(response.body.error.code, "admin_not_authorized");
    assert.equal(store.users.size, 0);
  });

  it("grants admin only to a verified allowlisted Google email", async () => {
    const { store, auth } = fixture();
    const adminSession = await auth.signInWithIdToken(
      "authorized-admin-id-token",
      "admin",
    );
    assert.equal(adminSession.user.role, "admin");
    assert.equal(adminSession.user.email, "DK80655@gmail.com");
    const refreshed = await auth.refresh(adminSession.refreshToken);
    assert.equal(refreshed.user.role, "admin");
    assert.equal(
      (await auth.authenticateAccessToken(refreshed.accessToken)).role,
      "admin",
    );

    await assert.rejects(
      auth.signInWithIdToken("new-google-id-token", "admin"),
      (error: unknown) =>
        error instanceof AuthError &&
        error.status === 403 &&
        error.code === "admin_not_authorized",
    );
    assert.equal(store.users.size, 1);
  });

  it("authorizes admin APIs only for allowlisted admin sessions", async () => {
    const { auth, institutionStore } = fixture();
    const app = createTestApp(auth, institutionStore);
    const unauthenticated = await request(app).get("/api/v1/admin/test");
    assert.equal(unauthenticated.status, 401);

    const contributor = await auth.signInWithIdToken(
      "new-google-id-token",
      "user",
    );
    const denied = await request(app)
      .get("/api/v1/admin/test")
      .set("Authorization", `Bearer ${contributor.accessToken}`);
    assert.equal(denied.status, 403);

    const admin = await auth.signInWithIdToken(
      "authorized-admin-id-token",
      "admin",
    );
    const allowed = await request(app)
      .get("/api/v1/admin/test")
      .set("Authorization", `Bearer ${admin.accessToken}`);
    assert.equal(allowed.status, 404);
  });

  it("supports authenticated institute CRUD, search, pagination and soft deactivation", async () => {
    const { auth, institutionStore } = fixture();
    const app = createTestApp(auth, institutionStore);
    const unauthenticated = await request(app).get(
      "/api/v1/admin/institutions",
    );
    assert.equal(unauthenticated.status, 401);

    const contributor = await auth.signInWithIdToken(
      "new-google-id-token",
      "user",
    );
    const forbidden = await request(app)
      .get("/api/v1/admin/institutions")
      .set("Authorization", `Bearer ${contributor.accessToken}`);
    assert.equal(forbidden.status, 403);

    const admin = await auth.signInWithIdToken(
      "authorized-admin-id-token",
      "admin",
    );
    const headers = { Authorization: `Bearer ${admin.accessToken}` };
    const created = await request(app)
      .post("/api/v1/admin/institutions")
      .set(headers)
      .send({
        name: "Delhi Technical University",
        shortName: "DTU",
        slug: "dtu",
        websiteUrl: "https://dtu.ac.in",
      });
    assert.equal(created.status, 201);
    assert.equal(created.body.isActive, true);

    const duplicate = await request(app)
      .post("/api/v1/admin/institutions")
      .set(headers)
      .send({
        name: "Duplicate DTU",
        shortName: "DTU",
        slug: "DTU",
        websiteUrl: "https://example.edu",
      });
    assert.equal(duplicate.status, 409);

    const invalid = await request(app)
      .post("/api/v1/admin/institutions")
      .set(headers)
      .send({ name: "Missing fields" });
    assert.equal(invalid.status, 400);

    const listed = await request(app)
      .get("/api/v1/admin/institutions?search=Delhi&page=1&pageSize=1")
      .set(headers);
    assert.equal(listed.status, 200);
    assert.equal(listed.body.total, 1);
    assert.equal(listed.body.items[0].slug, "dtu");

    const id = created.body.id as string;
    const detail = await request(app)
      .get(`/api/v1/admin/institutions/${id}`)
      .set(headers);
    assert.equal(detail.status, 200);

    const updated = await request(app)
      .patch(`/api/v1/admin/institutions/${id}`)
      .set(headers)
      .send({ shortName: "DTU Delhi" });
    assert.equal(updated.status, 200);
    assert.equal(updated.body.shortName, "DTU Delhi");

    const deactivated = await request(app)
      .patch(`/api/v1/admin/institutions/${id}/status`)
      .set(headers)
      .send({ isActive: false });
    assert.equal(deactivated.status, 200);
    assert.equal(deactivated.body.isActive, false);
    assert.equal(institutionStore.institutions.size, 1);
    assert.deepEqual((await request(app).get("/api/v1/institutions")).body, []);

    const reactivated = await request(app)
      .patch(`/api/v1/admin/institutions/${id}/status`)
      .set(headers)
      .send({ isActive: true });
    assert.equal(reactivated.body.isActive, true);
  });

  it("supports contributor institute requests, admin decisions, revocation and preserved history", async () => {
    const { auth, store, institutionStore, accessStore } = fixture();
    for (const token of ["new-google-id-token","second-google-id-token"]) {
      const student = await auth.signInWithIdToken(token,"user");
      await store.setContributorRole(student.user.id);
    }
    const app = createTestApp(auth, institutionStore, accessStore);
    const institution = await institutionStore.create({
      name: "Delhi Technical University",
      shortName: "DTU",
      slug: "dtu",
      websiteUrl: "https://dtu.ac.in",
    });
    const inactiveInstitution = await institutionStore.create({
      name: "Inactive University",
      shortName: "IU",
      slug: "inactive-university",
      websiteUrl: "https://inactive.example",
    });
    await institutionStore.setActive(inactiveInstitution.id, false);

    const contributor = await auth.signInWithIdToken(
      "new-google-id-token",
      "user",
    );
    const secondContributor = await auth.signInWithIdToken(
      "second-google-id-token",
      "user",
    );
    const admin = await auth.signInWithIdToken(
      "authorized-admin-id-token",
      "admin",
    );
    const contributorHeaders = {
      Authorization: `Bearer ${contributor.accessToken}`,
    };
    const adminHeaders = { Authorization: `Bearer ${admin.accessToken}` };

    const publicInstitutions = await request(app).get("/api/v1/institutions");
    assert.deepEqual(
      publicInstitutions.body.map((item: Institution) => item.id),
      [institution.id],
    );

    const unauthenticated = await request(app).get(
      "/api/v1/contributor/institution-access/requests",
    );
    assert.equal(unauthenticated.status, 401);
    const roleDenied = await request(app)
      .get("/api/v1/admin/contributors")
      .set(contributorHeaders);
    assert.equal(roleDenied.status, 403);

    const submitted = await request(app)
      .post("/api/v1/contributor/institution-access/requests")
      .set(contributorHeaders)
      .send({ institutionId: institution.id });
    assert.equal(submitted.status, 201);
    assert.equal(submitted.body.status, "pending");
    const secondContributorRequests = await request(app)
      .get("/api/v1/contributor/institution-access/requests")
      .set({ Authorization: `Bearer ${secondContributor.accessToken}` });
    assert.deepEqual(secondContributorRequests.body, []);

    const duplicate = await request(app)
      .post("/api/v1/contributor/institution-access/requests")
      .set(contributorHeaders)
      .send({ institutionId: institution.id });
    assert.equal(duplicate.status, 409);

    const inactiveRequest = await request(app)
      .post("/api/v1/contributor/institution-access/requests")
      .set(contributorHeaders)
      .send({ institutionId: inactiveInstitution.id });
    assert.equal(inactiveRequest.status, 404);

    const selfReview = await request(app)
      .post(
        `/api/v1/admin/institution-access/requests/${submitted.body.id}/decision`,
      )
      .set(contributorHeaders)
      .send({ decision: "approved" });
    assert.equal(selfReview.status, 403);

    const queue = await request(app)
      .get("/api/v1/admin/institution-access/requests?status=pending")
      .set(adminHeaders);
    assert.equal(queue.status, 200);
    assert.equal(queue.body.total, 1);
    assert.equal(queue.body.items[0].contributorEmail, "student@example.com");

    const contributors = await request(app)
      .get("/api/v1/admin/contributors?search=Study%20Student")
      .set(adminHeaders);
    assert.equal(contributors.status, 200);
    assert.equal(contributors.body.total, 1);
    assert.equal(contributors.body.items[0].id, contributor.user.id);
    assert.equal(secondContributor.user.role, "contributor");

    const approved = await request(app)
      .post(
        `/api/v1/admin/institution-access/requests/${submitted.body.id}/decision`,
      )
      .set(adminHeaders)
      .send({ decision: "approved", reviewNotes: "Verified contributor." });
    assert.equal(approved.status, 200);
    assert.equal(approved.body.request.status, "approved");
    assert.equal(approved.body.request.reviewedBy, admin.user.id);
    assert.equal(approved.body.assignment.status, "active");

    const profile = await request(app)
      .get(`/api/v1/admin/contributors/${contributor.user.id}`)
      .set(adminHeaders);
    assert.equal(profile.status, 200);
    assert.equal(profile.body.assignments.length, 1);
    const ownAssignments = await request(app)
      .get("/api/v1/contributor/institution-access/assignments")
      .set(contributorHeaders);
    assert.equal(ownAssignments.body.length, 1);
    const secondOwnAssignments = await request(app)
      .get("/api/v1/contributor/institution-access/assignments")
      .set({ Authorization: `Bearer ${secondContributor.accessToken}` });
    assert.deepEqual(secondOwnAssignments.body, []);

    const revoked = await request(app)
      .post(
        `/api/v1/admin/contributor-institution-assignments/${approved.body.assignment.id}/revoke`,
      )
      .set(adminHeaders);
    assert.equal(revoked.status, 200);
    assert.equal(revoked.body.status, "revoked");
    assert.equal(
      (
        await request(app)
          .get("/api/v1/contributor/institution-access/assignments")
          .set(contributorHeaders)
      ).body.length,
      0,
    );
    assert.equal(accessStore.assignments.size, 1);

    const reRequested = await request(app)
      .post("/api/v1/contributor/institution-access/requests")
      .set(contributorHeaders)
      .send({ institutionId: institution.id });
    assert.equal(reRequested.status, 201);
    const rejected = await request(app)
      .post(
        `/api/v1/admin/institution-access/requests/${reRequested.body.id}/decision`,
      )
      .set(adminHeaders)
      .send({
        decision: "rejected",
        reviewNotes: "Please provide affiliation.",
      });
    assert.equal(rejected.body.request.status, "rejected");
    assert.equal(rejected.body.assignment, null);
    const history = await request(app)
      .get("/api/v1/contributor/institution-access/requests")
      .set(contributorHeaders);
    assert.deepEqual(
      history.body.map((item: AccessRequest) => item.status).sort(),
      ["approved", "rejected"],
    );
  });
});

describe("student Google authentication", () => {
  it("reuses the winning account after a concurrent subject insert", async () => {
    const { auth, store } = fixture();
    const insert = store.createGoogleUser.bind(store);
    store.createGoogleUser = async (identity, intent) => {
      await insert(identity, intent);
      throw new Error("Concurrent Google subject insert");
    };
    const session = await auth.signInWithIdToken("new-google-id-token", "user");
    assert.equal(store.users.size, 1);
    assert.equal(session.user.id, [...store.users.values()][0].id);
    assert.equal(store.sessions.size, 1);
  });

  it("restores and logs out a student using only the browser cookie", async () => {
    const { auth } = fixture();
    const browser = request.agent(createTestApp(auth));
    const first = await browser.post("/api/v1/auth/google")
      .send({ idToken: "new-google-id-token", accountIntent: "user" }).expect(200);
    const restored = await browser.post("/api/v1/auth/refresh").send({}).expect(200);
    assert.deepEqual(restored.body.user, first.body.user);
    assert.equal(restored.body.refreshToken, undefined);
    await browser.post("/api/v1/auth/logout").send({}).expect(204);
    await browser.post("/api/v1/auth/refresh").send({}).expect(401);
    await assert.rejects(auth.authenticateAccessToken(restored.body.accessToken));
  });

  it("defaults to user and reuses the same subject across sign-ins", async () => {
    const { auth, store } = fixture();
    const app = createTestApp(auth);
    const first = await request(app).post("/api/v1/auth/google")
      .send({ idToken: "new-google-id-token" }).expect(200);
    const next = await request(app).post("/api/v1/auth/google")
      .send({ idToken: "returning-google-id-token", accountIntent: "user" }).expect(200);
    assert.equal(first.body.user.role, "user");
    assert.equal(first.body.user.id, next.body.user.id);
    assert.equal(store.users.size, 1);
    assert.equal(first.body.refreshToken, undefined);
    assert.ok(first.headers["set-cookie"]);
  });

  it("blocks role changes even for an allowlisted student", async () => {
    const { auth, store } = fixture();
    const token = "authorized-admin-id-token";
    await auth.signInWithIdToken(token, "user");
    for (const intent of ["admin", "contributor"] as const) {
      await assert.rejects(auth.signInWithIdToken(token, intent),
        (error: unknown) => error instanceof AuthError && error.status === 403);
    }
    assert.equal(store.users.get("google-admin-sub")?.role, "user");
    assert.equal(store.sessions.size, 1);
  });

  it("requires admin authorization and uses student sign-in after a grant", async () => {
    const {auth, store} = fixture();
    await assert.rejects(auth.signInWithIdToken("new-google-id-token","contributor"), AuthError);
    assert.equal(store.users.size,0);
    const student = await auth.signInWithIdToken("new-google-id-token","user");
    await store.setContributorRole(student.user.id);
    const contributor = await auth.signInWithIdToken("new-google-id-token","user");
    assert.equal(contributor.user.role,"contributor");
    assert.equal(contributor.user.id,student.user.id);
  });

  it("rotates student tokens and revokes both on logout", async () => {
    const { auth } = fixture();
    const first = await auth.signInWithIdToken("new-google-id-token", "user");
    const next = await auth.refresh(first.refreshToken);
    assert.deepEqual(next.user, first.user);
    await assert.rejects(auth.refresh(first.refreshToken));
    await auth.logout(next.refreshToken);
    await assert.rejects(auth.authenticateAccessToken(next.accessToken));
    await assert.rejects(auth.refresh(next.refreshToken));
  });
});
