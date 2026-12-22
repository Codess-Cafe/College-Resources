import test from "node:test";
import assert from "node:assert/strict";
import { driveId, drivePdf } from "../src/contributions/drive.js";
const id = "Example_Drive-123";
test("only supported Google file links are normalized", () => {
  for (const url of [
    `https://drive.google.com/open?id=${id}`,
    `https://drive.google.com/file/d/${id}/view?usp=sharing`,
  ])
    assert.equal(driveId(url), id);
  for (const url of [
    "http://localhost",
    "https://drive.google.com.evil.test/open?id=" + id,
    "https://drive.google.com/file/d/../view",
    "https://drive.google.com/drive/folders/" + id,
  ])
    assert.throws(() => driveId(url));
});
test("anonymous PDF downloads use a fixed origin and reject redirects", async () => {
  const pdf = "%PDF-1.4\n%%EOF";
  const result = await drivePdf(id, async (url, options) => {
    assert.equal(new URL(String(url)).hostname, "drive.usercontent.google.com");
    assert.equal(options?.redirect, "error");
    return new Response(pdf);
  });
  assert.equal(result.toString(), pdf);
});
test("access denial, unavailable files, unsafe redirects, HTML and excess sizes fail closed", async () => {
  for (const status of [302, 403, 404, 503, 200])
    await assert.rejects(
      drivePdf(id, async () => new Response("<html>", { status })),
    );
  await assert.rejects(
    drivePdf(
      id,
      async () =>
        new Response("%PDF-%%EOF", {
          headers: { "content-length": "99999999" },
        }),
    ),
  );
});
