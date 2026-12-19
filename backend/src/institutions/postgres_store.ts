import type { Pool } from "pg";
import { newId } from "../auth/token.js";
import type {
  Institution,
  InstitutionFields,
  InstitutionList,
  InstitutionStore,
} from "./types.js";

interface InstitutionRow {
  id: string;
  name: string;
  short_name: string;
  slug: string;
  website_url: string;
  is_active: boolean;
  created_at: Date | string;
  updated_at: Date | string;
}

const mapInstitution = (row: InstitutionRow): Institution => ({
  id: row.id,
  name: row.name,
  shortName: row.short_name,
  slug: row.slug,
  websiteUrl: row.website_url,
  isActive: row.is_active,
  createdAt: new Date(row.created_at).toISOString(),
  updatedAt: new Date(row.updated_at).toISOString(),
});

const selectFields = `
  id, name, short_name, slug, website_url, is_active, created_at, updated_at
`;

export class PostgresInstitutionStore implements InstitutionStore {
  constructor(private readonly pool: Pool) {}

  async list(input: {
    search: string;
    page: number;
    pageSize: number;
    activeOnly?: boolean;
  }): Promise<InstitutionList> {
    const values: unknown[] = [];
    const conditions: string[] = [];
    if (input.activeOnly) conditions.push("is_active = true");
    if (input.search) {
      values.push(`%${input.search}%`);
      conditions.push(
        `(name ILIKE $${values.length} OR short_name ILIKE $${values.length} OR slug ILIKE $${values.length})`,
      );
    }
    const where = conditions.length ? `WHERE ${conditions.join(" AND ")}` : "";
    const countResult = await this.pool.query<{ total: string }>(
      `SELECT count(*)::text AS total FROM institutions ${where}`,
      values,
    );
    const total = Number(countResult.rows[0]?.total ?? 0);
    const offset = (input.page - 1) * input.pageSize;
    const result = await this.pool.query<InstitutionRow>(
      `SELECT ${selectFields} FROM institutions ${where}
       ORDER BY lower(name), id
       LIMIT $${values.length + 1} OFFSET $${values.length + 2}`,
      [...values, input.pageSize, offset],
    );
    return {
      items: result.rows.map(mapInstitution),
      total,
      page: input.page,
      pageSize: input.pageSize,
    };
  }

  async get(id: string): Promise<Institution | null> {
    const result = await this.pool.query<InstitutionRow>(
      `SELECT ${selectFields} FROM institutions WHERE id = $1`,
      [id],
    );
    return result.rows[0] ? mapInstitution(result.rows[0]) : null;
  }

  async create(fields: Required<InstitutionFields>): Promise<Institution> {
    const result = await this.pool.query<InstitutionRow>(
      `INSERT INTO institutions
        (id, name, short_name, slug, website_url)
       VALUES ($1, $2, $3, $4, $5)
       RETURNING ${selectFields}`,
      [newId(), fields.name, fields.shortName, fields.slug, fields.websiteUrl],
    );
    return mapInstitution(result.rows[0]);
  }

  async update(
    id: string,
    fields: InstitutionFields,
  ): Promise<Institution | null> {
    const result = await this.pool.query<InstitutionRow>(
      `UPDATE institutions
       SET name = COALESCE($2, name),
           short_name = COALESCE($3, short_name),
           slug = COALESCE($4, slug),
           website_url = COALESCE($5, website_url),
           updated_at = now()
       WHERE id = $1
       RETURNING ${selectFields}`,
      [
        id,
        fields.name ?? null,
        fields.shortName ?? null,
        fields.slug ?? null,
        fields.websiteUrl ?? null,
      ],
    );
    return result.rows[0] ? mapInstitution(result.rows[0]) : null;
  }

  async setActive(id: string, isActive: boolean): Promise<Institution | null> {
    const result = await this.pool.query<InstitutionRow>(
      `UPDATE institutions SET is_active = $2, updated_at = now()
       WHERE id = $1
       RETURNING ${selectFields}`,
      [id, isActive],
    );
    return result.rows[0] ? mapInstitution(result.rows[0]) : null;
  }
}
