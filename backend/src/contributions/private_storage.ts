import { createHash, randomUUID } from "node:crypto";
import { createWriteStream } from "node:fs";
import { mkdir, readdir, rm, stat, rename } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { Transform } from "node:stream";
import { pipeline } from "node:stream/promises";
import type { IncomingMessage } from "node:http";
import { AuthError } from "../auth/errors.js";
import type { PrivateFileStorage } from "./types.js";

export const MAX_PDF_BYTES = 20 * 1024 * 1024;
const UUID_PATTERN =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

export class LocalPrivateFileStorage implements PrivateFileStorage {
  private readonly root: string;

  constructor(directory = join(tmpdir(), "codess-cafe-contributions")) {
    this.root = resolve(directory);
  }

  async initialize(): Promise<void> {
    await mkdir(this.root, { recursive: true, mode: 0o700 });
    await this.removeStaleTemporaryFiles();
  }

  async storePdf(
    storageId: string,
    request: IncomingMessage,
    expectedSize: number,
  ): Promise<string> {
    const finalPath = this.filePath(storageId);
    await mkdir(this.root, { recursive: true, mode: 0o700 });
    const temporaryPath = join(this.root, `${storageId}.${randomUUID()}.tmp`);
    const hash = createHash("sha256");
    let size = 0;
    let header = Buffer.alloc(0);
    let tail = Buffer.alloc(0);
    const validator = new Transform({
      transform(chunk: Buffer, _encoding, callback) {
        size += chunk.length;
        if (size > expectedSize || size > MAX_PDF_BYTES) {
          callback(new AuthError(413, "file_too_large", "PDF files must not exceed 20 MiB."));
          return;
        }
        hash.update(chunk);
        if (header.length < 5) {
          header = Buffer.concat([header, chunk]).subarray(0, 5);
        }
        tail = Buffer.concat([tail, chunk]).subarray(-2048);
        callback(null, chunk);
      },
    });

    try {
      await pipeline(
        request,
        validator,
        createWriteStream(temporaryPath, { flags: "wx", mode: 0o600 }),
      );
      if (size !== expectedSize) {
        throw new AuthError(
          400,
          "file_size_mismatch",
          "The uploaded byte count does not match the declared file size.",
        );
      }
      if (header.toString("ascii") !== "%PDF-" || !tail.includes(Buffer.from("%%EOF"))) {
        throw new AuthError(400, "invalid_pdf", "The uploaded file is not a complete PDF.");
      }
      await rename(temporaryPath, finalPath);
      return hash.digest("hex");
    } catch (error) {
      await rm(temporaryPath, { force: true });
      throw error;
    }
  }

  async delete(storageId: string): Promise<void> {
    await rm(this.filePath(storageId), { force: true });
  }

  async removeStaleTemporaryFiles(): Promise<void> {
    await mkdir(this.root, { recursive: true, mode: 0o700 });
    const cutoff = Date.now() - 24 * 60 * 60 * 1000;
    for (const name of await readdir(this.root)) {
      if (!/^[0-9a-f-]{36}\.[0-9a-f-]{36}\.tmp$/i.test(name)) continue;
      const path = join(this.root, name);
      const metadata = await stat(path);
      if (metadata.isFile() && metadata.mtimeMs < cutoff) {
        await rm(path, { force: true });
      }
    }
  }

  private filePath(storageId: string): string {
    if (!UUID_PATTERN.test(storageId)) {
      throw new AuthError(400, "invalid_storage_id", "Invalid storage identifier.");
    }
    return join(this.root, `${storageId}.pdf`);
  }
}
