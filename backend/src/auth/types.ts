export type UserRole = "admin" | "contributor" | "user";
export type AccountIntent = "admin" | "contributor" | "user";

export interface GoogleIdentity {
  sub: string;
  email: string;
  name: string;
  picture: string | null;
}

export interface AuthUser {
  id: string;
  email: string;
  displayName: string;
  avatarUrl: string | null;
  institutionId: string | null;
  role: UserRole;
}

export interface StoredUser extends AuthUser {
  status: string;
}

export interface SessionRecord {
  user: StoredUser;
  accessExpiresAt: Date;
  expiresAt: Date;
}

export interface AuthStore {
  findUserByGoogleSub(sub: string): Promise<StoredUser | null>;
  createGoogleUser(identity: GoogleIdentity, intent: AccountIntent): Promise<StoredUser>;
  setContributorRole(userId: string): Promise<StoredUser>;
  setAdminRole(userId: string, verifiedEmail: string): Promise<StoredUser>;
  createSession(input: {
    id: string;
    userId: string;
    accessTokenHash: string;
    refreshTokenHash: string;
    accessExpiresAt: Date;
    expiresAt: Date;
  }): Promise<void>;
  rotateSession(input: {
    refreshTokenHash: string;
    accessTokenHash: string;
    nextRefreshTokenHash: string;
    accessExpiresAt: Date;
  }): Promise<StoredUser | null>;
  findUserByAccessTokenHash(hash: string): Promise<StoredUser | null>;
  revokeSession(refreshTokenHash: string): Promise<void>;
}

export interface GoogleIdentityVerifier {
  verifyIdToken(idToken: string): Promise<GoogleIdentity>;
  exchangeAuthorizationCode(input: {
    authorizationCode: string;
    codeVerifier: string;
    redirectUri: string;
  }): Promise<GoogleIdentity>;
}

export interface IssuedSession {
  accessToken: string;
  refreshToken: string;
  expiresIn: number;
  user: AuthUser;
}
