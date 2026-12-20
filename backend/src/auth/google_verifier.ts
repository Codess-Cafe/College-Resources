import { OAuth2Client } from "google-auth-library";
import { invalidCredentials } from "./errors.js";
import type { GoogleIdentity, GoogleIdentityVerifier } from "./types.js";

// Library messages can contain the complete JWT and decoded claims.
// Only emit fixed categories, never the error object or its message.
function verificationFailure(error: unknown): string {
  if (!(error instanceof Error)) return "verification_failed";
  const message = error.message;
  if (message.startsWith("Failed to retrieve verification certificates")) {
    return "code" in error && error.code === "EACCES"
      ? "signing_keys_access_denied"
      : "signing_keys_unavailable";
  }
  if (message.startsWith("Wrong recipient")) return "audience_mismatch";
  if (message.startsWith("Invalid issuer")) return "invalid_issuer";
  if (message.startsWith("Token used too late")) return "expired";
  if (message.startsWith("Token used too early")) return "issued_in_future";
  if (message.startsWith("Expiration time too far")) return "expiration_too_far";
  if (message.startsWith("No pem found")) return "unknown_signing_key";
  if (message.startsWith("Invalid token signature")) return "invalid_signature";
  if (/^(Wrong number of segments|Can't parse token)/.test(message)) {
    return "malformed_id_token";
  }
  return "verification_failed";
}

export class GoogleTokenVerifier implements GoogleIdentityVerifier {
  private readonly oauthClient: OAuth2Client;

  constructor(
    private readonly clientIds: string[],
    clientSecret: string,
    private readonly diagnostics = false,
  ) {
    this.oauthClient = new OAuth2Client(clientIds[0], clientSecret || undefined);
  }

  async verifyIdToken(idToken: string): Promise<GoogleIdentity> {
    let rejectedClaim: string | undefined;
    try {
      const ticket = await this.oauthClient.verifyIdToken({
        idToken,
        audience: this.clientIds,
      });
      const payload = ticket.getPayload();
      const issuer = payload?.iss;
      if (
        !payload ||
        (issuer !== "accounts.google.com" &&
          issuer !== "https://accounts.google.com") ||
        !payload.exp ||
        payload.exp * 1000 <= Date.now() ||
        payload.email_verified !== true ||
        !payload.sub ||
        !payload.email
      ) {
        rejectedClaim = !payload ? "missing_payload"
          : issuer !== "accounts.google.com" && issuer !== "https://accounts.google.com"
            ? "invalid_issuer"
            : !payload.exp || payload.exp * 1000 <= Date.now()
              ? "expired_or_missing_expiration"
              : "missing_or_unverified_identity";
        throw invalidCredentials();
      }
      return {
        sub: payload.sub,
        email: payload.email,
        name: payload.name || payload.email,
        picture: payload.picture || null,
      };
    } catch (error) {
      if (this.diagnostics) {
        console.warn("[auth/google]", rejectedClaim ?? verificationFailure(error));
      }
      throw invalidCredentials();
    }
  }

  async exchangeAuthorizationCode(input: {
    authorizationCode: string;
    codeVerifier: string;
    redirectUri: string;
  }): Promise<GoogleIdentity> {
    try {
      const { tokens } = await this.oauthClient.getToken({
        code: input.authorizationCode,
        codeVerifier: input.codeVerifier,
        redirect_uri: input.redirectUri,
      });
      if (!tokens.id_token) throw invalidCredentials();
      return await this.verifyIdToken(tokens.id_token);
    } catch {
      throw invalidCredentials();
    }
  }
}
