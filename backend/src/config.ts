import "dotenv/config";

const required = (name: string): string => {
  const value = process.env[name]?.trim();
  if (!value) throw new Error(`Missing required environment variable: ${name}`);
  return value;
};

const positiveInteger = (name: string, fallback: number): number => {
  const value = Number(process.env[name] ?? fallback);
  if (!Number.isInteger(value) || value <= 0) {
    throw new Error(`${name} must be a positive integer.`);
  }
  return value;
};

export interface ServerConfig {
  nodeEnv: string;
  port: number;
  databaseUrl: string;
  googleClientIds: string[];
  googleClientSecret: string;
  adminEmailAllowlist: string[];
  allowedRedirectUris: string[];
  frontendOrigins: string[];
  accessTtlSeconds: number;
  refreshTtlSeconds: number;
  authCookieName: string;
  authCookieSameSite: "lax" | "strict" | "none";
  contributionStorageDir?: string;
}

export const loadConfig = (): ServerConfig => {
  const sameSite = process.env.AUTH_COOKIE_SAME_SITE?.toLowerCase() ?? "lax";
  if (sameSite !== "lax" && sameSite !== "strict" && sameSite !== "none") {
    throw new Error("AUTH_COOKIE_SAME_SITE must be lax, strict, or none.");
  }
  const googleClientIds = required("GOOGLE_CLIENT_IDS")
    .split(",")
    .map((clientId) => clientId.trim())
    .filter(Boolean);
  if (googleClientIds.length === 0) {
    throw new Error("GOOGLE_CLIENT_IDS must contain at least one client ID.");
  }
  return {
    nodeEnv: process.env.NODE_ENV ?? "development",
    port: positiveInteger("PORT", 8080),
    databaseUrl: required("DATABASE_URL"),
    googleClientIds,
    googleClientSecret: process.env.GOOGLE_CLIENT_SECRET ?? "",
    adminEmailAllowlist: (process.env.ADMIN_EMAIL_ALLOWLIST ?? "")
      .split(",")
      .map((email) => email.trim().toLowerCase())
      .filter(Boolean),
    allowedRedirectUris: (process.env.GOOGLE_ALLOWED_REDIRECT_URIS ?? "")
      .split(",")
      .map((uri) => uri.trim())
      .filter(Boolean),
    frontendOrigins: (process.env.FRONTEND_ORIGINS ?? "")
      .split(",")
      .map((origin) => origin.trim())
      .filter(Boolean),
    accessTtlSeconds: positiveInteger("ACCESS_TOKEN_TTL_SECONDS", 900),
    refreshTtlSeconds: positiveInteger("REFRESH_TOKEN_TTL_SECONDS", 2_592_000),
    authCookieName: process.env.AUTH_COOKIE_NAME ?? "study_hub_refresh",
    authCookieSameSite: sameSite,
    contributionStorageDir: process.env.CONTRIBUTION_STORAGE_DIR?.trim() || undefined,
  };
};
