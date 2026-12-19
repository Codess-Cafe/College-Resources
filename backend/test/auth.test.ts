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
      id: `user-${identity.sub}`,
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
    const entry = [...this.users.entries()].find(([, user]) => user.id === userId);
    assert.ok(entry);
    entry[1].role = "contributor";
    return { ...entry[1] };
  }

  async setAdminRole(userId: string, verifiedEmail: string): Promise<StoredUser> {
    const entry = [...this.users.entries()].find(([, user]) => user.id === userId);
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
    if (
      !session ||
      session.revoked ||
      session.expiresAt <= new Date()
    ) {
      return null;
    }
    this.sessions.delete(input.refreshTokenHash);
    const user = [...this.users.values()].find((candidate) =>
      session.userId === candidate.id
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
      ? [...this.users.values()].find((candidate) => candidate.id === session.userId)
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
  return { store, google, auth };
};

describe("contributor Google authentication", () => {
  it("creates a contributor account and issues a session for a new subject", async () => {
    const { store, auth } = fixture();
    const session = await auth.signInWithIdToken(
      "new-google-id-token",
      "contributor",
    );
    assert.equal(session.user.role, "contributor");
    assert.equal(store.users.size, 1);
    assert.equal(store.sessions.size, 1);
  });

  it("returns the same account for a returning Google subject", async () => {
    const { store, auth } = fixture();
    const first = await auth.signInWithIdToken("new-google-id-token", "contributor");
    const second = await auth.signInWithIdToken(
      "returning-google-id-token",
      "contributor",
    );
    assert.equal(first.user.id, second.user.id);
    assert.equal(second.user.email, "student@example.com");
    assert.equal(store.users.size, 1);
  });

  it("rejects an invalid or expired Google token", async () => {
    const { auth } = fixture();
    await assert.rejects(
      auth.signInWithIdToken("invalid-token", "contributor"),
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
      auth.signInWithIdToken("new-google-id-token", "contributor"),
      (error: unknown) => error instanceof AuthError && error.status === 403,
    );
    assert.equal(store.sessions.size, 0);
  });

  it("refreshes and revokes an application session", async () => {
    const { auth } = fixture();
    const initial = await auth.signInWithIdToken(
      "new-google-id-token",
      "contributor",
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
      "contributor",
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
    const { auth } = fixture();
    const app = createApp(auth, config);
    const unauthenticated = await request(app).get("/api/v1/me");
    assert.equal(unauthenticated.status, 401);

    const session = await auth.signInWithIdToken(
      "new-google-id-token",
      "contributor",
    );
    const response = await request(app)
      .get("/api/v1/me")
      .set("Authorization", `Bearer ${session.accessToken}`);
    assert.equal(response.status, 200);
    assert.equal(response.body.role, "contributor");
  });

  it("uses an HttpOnly refresh cookie for web and omits the token from JSON", async () => {
    const { auth } = fixture();
    const app = createApp(auth, config);
    const response = await request(app)
      .post("/api/v1/auth/google")
      .set("Origin", "https://study.example")
      .send({
        idToken: "new-google-id-token",
        accountIntent: "contributor",
      });
    assert.equal(response.status, 200);
    assert.equal(response.body.refreshToken, undefined);
    assert.match(response.headers["set-cookie"][0], /HttpOnly/i);
    assert.equal(response.headers["cache-control"], "no-store");
  });

  it("does not grant admin to an email outside the backend allowlist", async () => {
    const { auth, store } = fixture();
    const response = await request(createApp(auth, config))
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
    const { auth } = fixture();
    const app = createApp(auth, config);
    const unauthenticated = await request(app).get("/api/v1/admin/test");
    assert.equal(unauthenticated.status, 401);

    const contributor = await auth.signInWithIdToken(
      "new-google-id-token",
      "contributor",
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
});
