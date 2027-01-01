import { integrationRouter } from "./integration.js";
import { Pool } from "pg";
import { createApp } from "./app.js";
import { loadConfig } from "./config.js";
import { GoogleTokenVerifier } from "./auth/google_verifier.js";
import { PostgresAuthStore } from "./auth/postgres_store.js";
import { AuthService } from "./auth/service.js";
import { PostgresInstitutionStore } from "./institutions/postgres_store.js";
import { PostgresInstitutionAccessStore } from "./institution_access/postgres_store.js";
import { PostgresInstitutionRequestStore } from "./institution_requests/postgres_store.js";
import { PostgresContributionStore } from "./contributions/postgres_store.js";
import { ContributionService, UnavailableAcademicCatalog } from "./contributions/service.js";
import { LocalPrivateFileStorage } from "./contributions/private_storage.js";

const config = loadConfig();
const pool = new Pool({ connectionString: config.databaseUrl });
const store = new PostgresAuthStore(pool);
const institutionStore = new PostgresInstitutionStore(pool);
const institutionAccessStore = new PostgresInstitutionAccessStore(pool);
const institutionRequestStore = new PostgresInstitutionRequestStore(pool);
const contributionStorage = new LocalPrivateFileStorage(
  config.contributionStorageDir,
);
const contributionStore = new PostgresContributionStore(pool);
const contributions = new ContributionService(
  contributionStore,
  contributionStorage,
  new UnavailableAcademicCatalog(),
);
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
await contributionStorage.initialize();
await contributions.cleanupExpiredUploads();
const app = createApp(
  auth,
  config,
  institutionStore,
  institutionAccessStore,
  contributions,
  integrationRouter(pool, contributionStorage),
  institutionRequestStore,
);

const server = app.listen(config.port, () => {
  console.info(`Codess Study Hub API listening on port ${config.port}.`);
});

const uploadCleanup = setInterval(() => {
  void contributions.cleanupExpiredUploads().catch((error: unknown) => {
    console.error("Could not clean expired contribution uploads.", error);
  });
}, 60 * 60 * 1000);
uploadCleanup.unref();

const shutdown = (): void => {
  clearInterval(uploadCleanup);
  server.close(() => {
    void pool.end().then(() => process.exit(0));
  });
};

process.on("SIGINT", shutdown);
process.on("SIGTERM", shutdown);
