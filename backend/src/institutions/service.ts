import { AuthError } from "../auth/errors.js";
import type {
  Institution,
  InstitutionFields,
  InstitutionStore,
} from "./types.js";

const slugPattern = /^[a-z0-9]+(?:-[a-z0-9]+)*$/;
const uuidPattern =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

const requiredText = (value: unknown, field: string, maxLength: number): string => {
  if (typeof value !== "string" || !value.trim()) {
    throw new AuthError(400, "invalid_institution", `${field} is required.`);
  }
  const text = value.trim();
  if (text.length > maxLength) {
    throw new AuthError(
      400,
      "invalid_institution",
      `${field} must be ${maxLength} characters or fewer.`,
    );
  }
  return text;
};

const websiteUrl = (value: unknown): string => {
  const text = requiredText(value, "websiteUrl", 2048);
  let url: URL;
  try {
    url = new URL(text);
  } catch {
    throw new AuthError(400, "invalid_institution", "websiteUrl must be a valid URL.");
  }
  if (!["http:", "https:"].includes(url.protocol) || !url.hostname) {
    throw new AuthError(400, "invalid_institution", "websiteUrl must use HTTP or HTTPS.");
  }
  return url.toString();
};

const normalizeFields = (
  input: Record<string, unknown>,
  partial: boolean,
): InstitutionFields => {
  const allowed = new Set(["name", "shortName", "slug", "websiteUrl"]);
  if (Object.keys(input).some((key) => !allowed.has(key))) {
    throw new AuthError(400, "invalid_institution", "Unsupported institution field.");
  }

  const fields: InstitutionFields = {};
  if (!partial || Object.hasOwn(input, "name")) {
    fields.name = requiredText(input.name, "name", 200);
  }
  if (!partial || Object.hasOwn(input, "shortName")) {
    fields.shortName = requiredText(input.shortName, "shortName", 60);
  }
  if (!partial || Object.hasOwn(input, "slug")) {
    const slug = requiredText(input.slug, "slug", 120).toLowerCase();
    if (!slugPattern.test(slug)) {
      throw new AuthError(
        400,
        "invalid_institution",
        "slug must contain lowercase letters, numbers, and single hyphens.",
      );
    }
    fields.slug = slug;
  }
  if (!partial || Object.hasOwn(input, "websiteUrl")) {
    fields.websiteUrl = websiteUrl(input.websiteUrl);
  }
  if (partial && Object.keys(fields).length === 0) {
    throw new AuthError(400, "invalid_institution", "Provide at least one field to update.");
  }
  return fields;
};

export const validateInstitutionCreateInput = (
  input: unknown,
): Required<InstitutionFields> => {
  if (typeof input !== "object" || input === null || Array.isArray(input)) {
    throw new AuthError(400, "invalid_institution", "A JSON object is required.");
  }
  return normalizeFields(
    input as Record<string, unknown>,
    false,
  ) as Required<InstitutionFields>;
};

const raiseIfDuplicate = (error: unknown): never => {
  if (
    typeof error === "object" &&
    error !== null &&
    "code" in error &&
    error.code === "23505"
  ) {
    throw new AuthError(
      409,
      "duplicate_institution_identifier",
      "An institute with this slug already exists.",
    );
  }
  throw error;
};

export class InstitutionService {
  constructor(private readonly store: InstitutionStore) {}

  async list(input: { search: string; page: number; pageSize: number }) {
    if (input.search.length > 100) {
      throw new AuthError(400, "invalid_search", "Search must be 100 characters or fewer.");
    }
    return this.store.list(input);
  }

  async listActive(): Promise<Institution[]> {
    const result = await this.store.list({
      search: "",
      page: 1,
      pageSize: 1000,
      activeOnly: true,
    });
    return result.items;
  }

  async get(id: string): Promise<Institution> {
    this.validateId(id);
    const institution = await this.store.get(id);
    if (!institution) {
      throw new AuthError(404, "institution_not_found", "Institute not found.");
    }
    return institution;
  }

  async create(input: unknown): Promise<Institution> {
    const fields = normalizeFields(this.asObject(input), false) as Required<InstitutionFields>;
    try {
      return await this.store.create(fields);
    } catch (error) {
      return raiseIfDuplicate(error);
    }
  }

  async update(id: string, input: unknown): Promise<Institution> {
    this.validateId(id);
    const fields = normalizeFields(this.asObject(input), true);
    try {
      const institution = await this.store.update(id, fields);
      if (!institution) {
        throw new AuthError(404, "institution_not_found", "Institute not found.");
      }
      return institution;
    } catch (error) {
      if (error instanceof AuthError) throw error;
      return raiseIfDuplicate(error);
    }
  }

  async setActive(id: string, isActive: unknown): Promise<Institution> {
    this.validateId(id);
    if (typeof isActive !== "boolean") {
      throw new AuthError(400, "invalid_status", "isActive must be a boolean.");
    }
    const institution = await this.store.setActive(id, isActive);
    if (!institution) {
      throw new AuthError(404, "institution_not_found", "Institute not found.");
    }
    return institution;
  }

  private validateId(id: string): void {
    if (!uuidPattern.test(id)) {
      throw new AuthError(400, "invalid_institution_id", "Institute ID must be a UUID.");
    }
  }

  private asObject(input: unknown): Record<string, unknown> {
    if (typeof input !== "object" || input === null || Array.isArray(input)) {
      throw new AuthError(400, "invalid_institution", "A JSON object is required.");
    }
    return input as Record<string, unknown>;
  }
}
