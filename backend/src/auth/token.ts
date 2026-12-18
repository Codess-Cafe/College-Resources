import { createHash, randomBytes, randomUUID } from "node:crypto";

export const createOpaqueToken = (bytes = 32): string =>
  randomBytes(bytes).toString("base64url");

export const hashToken = (token: string): string =>
  createHash("sha256").update(token).digest("hex");

export const newId = (): string => randomUUID();
