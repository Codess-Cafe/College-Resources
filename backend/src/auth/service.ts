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
    if (user.role === "admin") {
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
    if (!user || user.status !== "active" || user.role === "admin") {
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
    let user = await this.store.findUserByGoogleSub(identity.sub);
    if (!user) {
      try {
        user = await this.store.createGoogleUser(identity, intent);
      } catch (error) {
        const racedUser = await this.store.findUserByGoogleSub(identity.sub);
        if (!racedUser) throw error;
        user =
          intent === "contributor" && racedUser.role === "user"
            ? await this.store.setContributorRole(racedUser.id)
            : racedUser;
      }
    } else if (intent === "contributor" && user.role === "user") {
      user = await this.store.setContributorRole(user.id);
    }

    if (user.status !== "active") {
      throw new AuthError(403, "account_disabled", "This account is disabled.");
    }
    if (user.role === "admin") {
      throw new AuthError(
        403,
        "admin_auth_out_of_scope",
        "Administrator sign-in is not enabled by this authentication flow.",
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
}
