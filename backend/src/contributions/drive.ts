import { createHash } from "node:crypto";
import { AuthError } from "../auth/errors.js";
import { MAX_PDF_BYTES } from "./private_storage.js";

const validId = /^[a-zA-Z0-9_-]{10,200}$/;
export function driveId(link: string): string {
  const invalid = new AuthError(
    400,
    "invalid_drive",
    "Enter a Google Drive file sharing link.",
  );
  if (
    link.length > 2048 ||
    !link.startsWith("https://drive.google.com/") ||
    /[\\\s]/.test(link)
  )
    throw invalid;
  const url = new URL(link);
  const id =
    url.pathname === "/open" && url.searchParams.getAll("id").length === 1
      ? url.searchParams.get("id")
      : /^\/file\/d\/([^/]+)(?:\/view)?\/?$/.exec(url.pathname)?.[1];
  if (!id || !validId.test(id)) throw invalid;
  return id;
}

export const digest = (bytes: Buffer) =>
  createHash("sha256").update(bytes).digest("hex");

export async function drivePdf(id: string, download = fetch): Promise<Buffer> {
  if (!validId.test(id))
    throw new AuthError(400, "invalid_drive", "Invalid Drive identifier.");
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 15000);
  try {
    const result = await download(
      "https://drive.usercontent.google.com/download?export=download&id=" + id,
      { redirect: "error", signal: controller.signal, credentials: "omit" },
    );
    if (
      !result.ok ||
      !result.body ||
      Number(result.headers.get("content-length")) > MAX_PDF_BYTES
    )
      throw new Error();
    const reader = result.body.getReader();
    let size = 0;
    const chunks: Uint8Array[] = [];
    for (;;) {
      const { done, value } = await reader.read();
      if (done) break;
      size += value.length;
      if (size > MAX_PDF_BYTES) throw new Error();
      chunks.push(value);
    }
    const bytes = Buffer.concat(chunks);
    if (
      !bytes.subarray(0, 5).equals(Buffer.from("%PDF-")) ||
      !bytes.subarray(-1024).includes("%%EOF")
    )
      throw new Error();
    return bytes;
  } catch {
    throw new AuthError(
      422,
      "drive_unavailable",
      "Cannot read this PDF. Check Anyone with the link, download access and the 20 MB limit, or upload a PDF.",
    );
  } finally {
    clearTimeout(timer);
    controller.abort();
  }
}
