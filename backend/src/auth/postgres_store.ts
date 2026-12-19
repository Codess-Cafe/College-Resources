import type { Pool } from "pg";
import { newId } from "./token.js";
import type {
  AccountIntent,
  AuthStore,
  GoogleIdentity,
  StoredUser,
} from "./types.js";

interface UserRow {
  id: string;
  email: string;
  display_name: string;
  avatar_url: string | null;
  institution_id: string | null;
  role: StoredUser["role"];
  status: string;
}

const mapUser = (row: UserRow): StoredUser => ({
  id: row.id,
  email: row.email,
  displayName: row.display_name,
  avatarUrl: row.avatar_url,
  institutionId: row.institution_id,
  role: row.role,
  status: row.status,
});

const userSelect = `
  SELECT u.id, u.email, u.display_name, u.avatar_url,
         u.institution_id, u.role, u.status
  FROM users u
`;

export class PostgresAuthStore implements AuthStore {
  constructor(private readonly pool: Pool) {}

  async findUserByGoogleSub(sub: string): Promise<StoredUser | null> {
    const result = await this.pool.query<UserRow>(
      `${userSelect}
       JOIN oauth_accounts oa ON oa.user_id = u.id
       WHERE oa.provider = 'google' AND oa.provider_account_id = $1`,
      [sub],
    );
    return result.rows[0] ? mapUser(result.rows[0]) : null;
  }

  async createGoogleUser(
    identity: GoogleIdentity,
    intent: AccountIntent,
  ): Promise<StoredUser> {
    const client = await this.pool.connect();
    try {
      await client.query("BEGIN");
      const found = await client.query<UserRow>(
        `${userSelect}
         JOIN oauth_accounts oa ON oa.user_id = u.id
         WHERE oa.provider = 'google' AND oa.provider_account_id = $1
         FOR UPDATE OF u`,
        [identity.sub],
      );
      if (found.rows[0]) {
        await client.query("COMMIT");
        return mapUser(found.rows[0]);
      }

      const id = newId();
      const inserted = await client.query<UserRow>(
        `INSERT INTO users
          (id, email, display_name, avatar_url, role, status)
         VALUES ($1, $2, $3, $4, $5, 'active')
         RETURNING id, email, display_name, avatar_url,
                   institution_id, role, status`,
        [
          id,
          identity.email,
          identity.name,
          identity.picture,
          intent,
        ],
      );
      await client.query(
        `INSERT INTO oauth_accounts (id, user_id, provider, provider_account_id)
         VALUES ($1, $2, 'google', $3)`,
        [newId(), id, identity.sub],
      );
      await client.query("COMMIT");
      return mapUser(inserted.rows[0]);
    } catch (error) {
      await client.query("ROLLBACK");
      throw error;
    } finally {
      client.release();
    }
  }

  async setContributorRole(userId: string): Promise<StoredUser> {
    const result = await this.pool.query<UserRow>(
      `UPDATE users SET role = 'contributor', updated_at = now()
       WHERE id = $1 AND role = 'user'
       RETURNING id, email, display_name, avatar_url,
                 institution_id, role, status`,
      [userId],
    );
    if (!result.rows[0]) {
      const existing = await this.pool.query<UserRow>(
        `${userSelect} WHERE u.id = $1`,
        [userId],
      );
      if (!existing.rows[0]) throw new Error("User no longer exists.");
      return mapUser(existing.rows[0]);
    }
    return mapUser(result.rows[0]);
  }

  async setAdminRole(
    userId: string,
    verifiedEmail: string,
  ): Promise<StoredUser> {
    const result = await this.pool.query<UserRow>(
      `UPDATE users SET role = 'admin', email = $2, updated_at = now()
       WHERE id = $1
       RETURNING id, email, display_name, avatar_url,
                 institution_id, role, status`,
      [userId, verifiedEmail],
    );
    if (!result.rows[0]) throw new Error("User no longer exists.");
    return mapUser(result.rows[0]);
  }

  async createSession(input: {
    id: string;
    userId: string;
    accessTokenHash: string;
    refreshTokenHash: string;
    accessExpiresAt: Date;
    expiresAt: Date;
  }): Promise<void> {
    await this.pool.query(
      `INSERT INTO auth_sessions
        (id, user_id, access_token_hash, refresh_token_hash,
         access_expires_at, expires_at)
       VALUES ($1, $2, $3, $4, $5, $6)`,
      [
        input.id,
        input.userId,
        input.accessTokenHash,
        input.refreshTokenHash,
        input.accessExpiresAt,
        input.expiresAt,
      ],
    );
  }

  async rotateSession(input: {
    refreshTokenHash: string;
    accessTokenHash: string;
    nextRefreshTokenHash: string;
    accessExpiresAt: Date;
  }): Promise<StoredUser | null> {
    const client = await this.pool.connect();
    try {
      await client.query("BEGIN");
      const session = await client.query<{ id: string; user_id: string }>(
        `SELECT id, user_id FROM auth_sessions
         WHERE refresh_token_hash = $1 AND revoked_at IS NULL
           AND expires_at > now()
         FOR UPDATE`,
        [input.refreshTokenHash],
      );
      if (!session.rows[0]) {
        await client.query("ROLLBACK");
        return null;
      }
      const result = await client.query<UserRow>(
        `${userSelect}
         JOIN auth_sessions s ON s.user_id = u.id
         WHERE s.id = $1 AND u.status = 'active'`,
        [session.rows[0].id],
      );
      if (!result.rows[0]) {
        await client.query(
          "UPDATE auth_sessions SET revoked_at = now() WHERE id = $1",
          [session.rows[0].id],
        );
        await client.query("COMMIT");
        return null;
      }
      await client.query(
        `UPDATE auth_sessions
         SET access_token_hash = $2, refresh_token_hash = $3,
             access_expires_at = $4
         WHERE id = $1`,
        [
          session.rows[0].id,
          input.accessTokenHash,
          input.nextRefreshTokenHash,
          input.accessExpiresAt,
        ],
      );
      await client.query("COMMIT");
      return mapUser(result.rows[0]);
    } catch (error) {
      await client.query("ROLLBACK");
      throw error;
    } finally {
      client.release();
    }
  }

  async findUserByAccessTokenHash(hash: string): Promise<StoredUser | null> {
    const result = await this.pool.query<UserRow>(
      `${userSelect}
       JOIN auth_sessions s ON s.user_id = u.id
       WHERE s.access_token_hash = $1 AND s.revoked_at IS NULL
         AND s.access_expires_at > now() AND s.expires_at > now()`,
      [hash],
    );
    return result.rows[0] ? mapUser(result.rows[0]) : null;
  }

  async revokeSession(refreshTokenHash: string): Promise<void> {
    await this.pool.query(
      `UPDATE auth_sessions SET revoked_at = now()
       WHERE refresh_token_hash = $1 AND revoked_at IS NULL`,
      [refreshTokenHash],
    );
  }
}
