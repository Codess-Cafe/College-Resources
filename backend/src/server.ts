import { Pool } from "pg";
import { createApp } from "./app.js";
import { loadConfig } from "./config.js";
import { GoogleTokenVerifier } from "./auth/google_verifier.js";
import { PostgresAuthStore } from "./auth/postgres_store.js";
import { AuthService } from "./auth/service.js";
import { PostgresInstitutionStore } from "./institutions/postgres_store.js";
import { PostgresInstitutionAccessStore } from "./institution_access/postgres_store.js";

const config = loadConfig();
const pool = new Pool({ connectionString: config.databaseUrl });
const store = new PostgresAuthStore(pool);
const institutionStore = new PostgresInstitutionStore(pool);
const institutionAccessStore = new PostgresInstitutionAccessStore(pool);
const google = new GoogleTokenVerifier(
  config.googleClientIds,
  config.googleClientSecret,
  config.nodeEnv === "development",
);
const auth = new AuthService(
  store,
  google,
  config.accessTtlSeconds,
  config.refreshTtlSeconds,
  config.adminEmailAllowlist,
);
const app = createApp(auth, config, institutionStore, institutionAccessStore);

const server = app.listen(config.port, () => {
  console.info(`Codess Study Hub API listening on port ${config.port}.`);
});

const shutdown = (): void => {
  server.close(() => {
    void pool.end().then(() => process.exit(0));
  });
};

process.on("SIGINT", shutdown);
process.on("SIGTERM", shutdown);
