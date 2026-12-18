export class AuthError extends Error {
  constructor(
    readonly status: number,
    readonly code: string,
    message: string,
  ) {
    super(message);
    this.name = "AuthError";
  }
}

export const invalidCredentials = () =>
  new AuthError(401, "invalid_credentials", "The Google identity token is invalid or expired.");

export const invalidSession = () =>
  new AuthError(401, "invalid_session", "The session is invalid or expired.");
