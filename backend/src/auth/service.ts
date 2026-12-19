import { AuthError, invalidCredentials, invalidSession } from "./errors.js";
import { createOpaqueToken, hashToken, newId } from "./token.js";
import type {
  AccountIntent,
  AuthStore,
  AuthUser,
  GoogleIdentity,
  GoogleIdentityVerifier,
  IssuedSession,
  StoredUser,
} from "./types.js";

const publicUser = (user: StoredUser): AuthUser => ({
  id: user.id,
  email: user.email,
  displayName: user.displayName,
  avatarUrl: user.avatarUrl,
  institutionId: user.institutionId,
  role: user.role,
});

export class AuthService {
  constructor(
    private readonly store: AuthStore,
    private readonly google: GoogleIdentityVerifier,
    private readonly accessTtlSeconds: number,
    private readonly refreshTtlSeconds: number,
    private readonly adminEmailAllowlist: string[],
  ) {}

  async signInWithIdToken(
    idToken: string,
    intent: AccountIntent,
  ): Promise<IssuedSession> {
    const identity = await this.google.verifyIdToken(idToken);
    return this.issueForIdentity(identity, intent);
  }

  async signInWithAuthorizationCode(input: {
    authorizationCode: string;
    codeVerifier: string;
    redirectUri: string;
    intent: AccountIntent;
  }): Promise<IssuedSession> {
    const identity = await this.google.exchangeAuthorizationCode(input);
    return this.issueForIdentity(identity, input.intent);
  }

  async refresh(refreshToken: string): Promise<IssuedSession> {
    if (!refreshToken || refreshToken.length < 32) throw invalidSession();
    const accessToken = createOpaqueToken();
    const nextRefreshToken = createOpaqueToken(48);
    const accessExpiresAt = this.accessExpiry();
    const user = await this.store.rotateSession({
      refreshTokenHash: hashToken(refreshToken),
      accessTokenHash: hashToken(accessToken),
      nextRefreshTokenHash: hashToken(nextRefreshToken),
      accessExpiresAt,
    });
    if (!user || user.status !== "active") {
      throw invalidSession();
    }
    if (
      user.role === "admin" &&
      !this.isAdminEmailAllowed(user.email)
    ) {
      await this.store.revokeSession(hashToken(nextRefreshToken));
      throw invalidSession();
    }
    return {
      accessToken,
      refreshToken: nextRefreshToken,
      expiresIn: this.accessTtlSeconds,
      user: publicUser(user),
    };
  }

  async authenticateAccessToken(accessToken: string): Promise<AuthUser> {
    if (!accessToken || accessToken.length < 32) throw invalidSession();
    const user = await this.store.findUserByAccessTokenHash(hashToken(accessToken));
    if (
      !user ||
      user.status !== "active" ||
      (user.role === "admin" && !this.isAdminEmailAllowed(user.email))
    ) {
      throw invalidSession();
    }
    return publicUser(user);
  }

  async logout(refreshToken: string | undefined): Promise<void> {
    if (refreshToken && refreshToken.length >= 32) {
      await this.store.revokeSession(hashToken(refreshToken));
    }
  }

  private async issueForIdentity(
    identity: GoogleIdentity,
    intent: AccountIntent,
  ): Promise<IssuedSession> {
    if (intent === "admin" && !this.isAdminEmailAllowed(identity.email)) {
      throw new AuthError(
        403,
        "admin_not_authorized",
        "This Google account is not authorized for administrator access.",
      );
    }

    let user = await this.store.findUserByGoogleSub(identity.sub);
    if (!user) {
      try {
        user = await this.store.createGoogleUser(identity, intent);
      } catch (error) {
        const racedUser = await this.store.findUserByGoogleSub(identity.sub);
        if (!racedUser) throw error;
        user = await this.applyRequestedRole(racedUser, identity, intent);
      }
    } else {
      user = await this.applyRequestedRole(user, identity, intent);
    }

    if (user.status !== "active") {
      throw new AuthError(403, "account_disabled", "This account is disabled.");
    }
    if (user.role === "admin" && intent !== "admin") {
      throw new AuthError(
        403,
        "admin_sign_in_required",
        "This account must use administrator sign-in.",
      );
    }

    const accessToken = createOpaqueToken();
    const refreshToken = createOpaqueToken(48);
    const accessExpiresAt = this.accessExpiry();
    const expiresAt = new Date(Date.now() + this.refreshTtlSeconds * 1000);
    await this.store.createSession({
      id: newId(),
      userId: user.id,
      accessTokenHash: hashToken(accessToken),
      refreshTokenHash: hashToken(refreshToken),
      accessExpiresAt,
      expiresAt,
    });
    return {
      accessToken,
      refreshToken,
      expiresIn: this.accessTtlSeconds,
      user: publicUser(user),
    };
  }

  private accessExpiry(): Date {
    return new Date(Date.now() + this.accessTtlSeconds * 1000);
  }

  private async applyRequestedRole(
    user: StoredUser,
    identity: GoogleIdentity,
    intent: AccountIntent,
  ): Promise<StoredUser> {
    if (intent === "admin") {
      return this.store.setAdminRole(user.id, identity.email);
    }
    if (intent === "contributor" && user.role === "user") {
      return this.store.setContributorRole(user.id);
    }
    return user;
  }

  private isAdminEmailAllowed(email: string): boolean {
    const normalizedEmail = email.trim().toLowerCase();
    return this.adminEmailAllowlist.includes(normalizedEmail);
  }
}
