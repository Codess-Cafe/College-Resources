import { OAuth2Client } from "google-auth-library";
import { invalidCredentials } from "./errors.js";
import type { GoogleIdentity, GoogleIdentityVerifier } from "./types.js";

export class GoogleTokenVerifier implements GoogleIdentityVerifier {
  private readonly oauthClient: OAuth2Client;

  constructor(
    private readonly clientIds: string[],
    clientSecret: string,
  ) {
    this.oauthClient = new OAuth2Client(clientIds[0], clientSecret || undefined);
  }

  async verifyIdToken(idToken: string): Promise<GoogleIdentity> {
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
        throw invalidCredentials();
      }
      return {
        sub: payload.sub,
        email: payload.email,
        name: payload.name || payload.email,
        picture: payload.picture || null,
      };
    } catch {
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
