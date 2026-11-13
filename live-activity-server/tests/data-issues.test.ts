import assert from "node:assert/strict";
import type { IncomingMessage } from "node:http";
import { Readable } from "node:stream";
import { test } from "node:test";
import { readJsonBody } from "../lib/auth.js";
import {
  MAX_IMAGE_BYTES,
  MAX_IMAGES,
  MAX_TOTAL_IMAGE_BYTES,
  discordForm,
  discordPayload,
  sendDataIssueToDiscord,
  stripJpegMetadata,
  validateDataIssueReport,
} from "../lib/data-issues.js";

const report = {
  reportID: "abc",
  title: "Trip 1977 · Union Station → Niagara Falls",
  categories: [
    { section: "Delay or cancellation", label: "Not showing a delay" },
    { section: "Platform", label: "Platform is wrong or missing" },
  ],
  details: "Board said platform 9, app says 12. @everyone",
  summary: [{ name: "Line", value: "Lakeshore West" }],
  trip: { tripNumber: "1977" },
  diagnostics: "[12:00] [API] ok",
  app: { version: "1.0", build: "42", os: "iOS 27.0", device: "iPhone" },
};

test("a report needs at least one selected issue", () => {
  assert.throws(() => validateDataIssueReport({ ...report, categories: [] }), /at least one issue/);
});

test("Discord payload groups issues by section, keeps notes, and never pings", () => {
  const payload = discordPayload(validateDataIssueReport(report));
  const embed = payload.embeds[0];
  assert.match(embed.description, /\*\*Platform\*\*\n• Platform is wrong or missing/);
  assert.match(embed.description, /Board said platform 9/);
  assert.deepEqual(payload.allowed_mentions, { parse: [] });
  assert.deepEqual(payload.attachments.map((a) => a.filename), ["trip.json", "diagnostics.txt"]);
  assert.equal(embed.fields[0].value, "Lakeshore West");
});

test("oversized diagnostics are rejected", () => {
  assert.throws(() => validateDataIssueReport({ ...report, diagnostics: "x".repeat(600 * 1024) }), /too large/);
});

function segment(marker: number, payload: Buffer): Buffer {
  const header = Buffer.alloc(4);
  header[0] = 0xff;
  header[1] = marker;
  header.writeUInt16BE(payload.length + 2, 2);
  return Buffer.concat([header, payload]);
}

/** Minimal JPEG-shaped bytes: JFIF, EXIF with a GPS marker string, a comment, DQT, then scan data. */
function fakeJpeg(scanBytes = 16): Buffer {
  return Buffer.concat([
    Buffer.from([0xff, 0xd8]),
    segment(0xe0, Buffer.from("JFIF\0")),
    segment(0xe1, Buffer.from("Exif\0\0GPSLatitude 43.6")),
    segment(0xfe, Buffer.from("taken at home")),
    segment(0xdb, Buffer.alloc(65, 1)),
    Buffer.from([0xff, 0xda]),
    Buffer.alloc(scanBytes, 7),
    Buffer.from([0xff, 0xd9]),
  ]);
}

test("text-only reports still validate with no images", () => {
  const validated = validateDataIssueReport(report);
  assert.deepEqual(validated.images, []);
  const payload = discordPayload(validated);
  assert.equal("image" in payload.embeds[0], false);
  assert.equal(payload.attachments.length, 2);
});

test("JPEG metadata is stripped but image data is kept", () => {
  const stripped = stripJpegMetadata(fakeJpeg());
  assert.ok(stripped);
  assert.equal(stripped.includes(Buffer.from("GPSLatitude")), false);
  assert.equal(stripped.includes(Buffer.from("taken at home")), false);
  assert.equal(stripped.includes(Buffer.from("JFIF")), true);
  assert.deepEqual([...stripped.subarray(-2)], [0xff, 0xd9]);
  assert.equal(stripJpegMetadata(Buffer.from("not a jpeg")), null);
});

test("screenshots become Discord attachments with the first as the embed image", async () => {
  const validated = validateDataIssueReport({
    ...report,
    images: [{ data: fakeJpeg().toString("base64") }, { data: fakeJpeg().toString("base64"), filename: "../../evil.exe" }],
  });
  assert.deepEqual(validated.images.map((i) => i.filename), ["screenshot-1.jpg", "screenshot-2.jpg"]);
  const payload = discordPayload(validated);
  assert.deepEqual(payload.embeds[0].image, { url: "attachment://screenshot-1.jpg" });
  assert.deepEqual(payload.attachments.map((a) => [a.id, a.filename]), [
    [0, "trip.json"], [1, "diagnostics.txt"], [2, "screenshot-1.jpg"], [3, "screenshot-2.jpg"],
  ]);

  const form = discordForm(validated);
  const file = form.get("files[3]");
  assert.ok(file instanceof Blob);
  assert.equal(file.type, "image/jpeg");
  const bytes = Buffer.from(await file.arrayBuffer());
  assert.equal(bytes.includes(Buffer.from("GPSLatitude")), false);
});

test("non-JPEG, malformed, oversized, or too many images are rejected", () => {
  const png = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]).toString("base64");
  assert.throws(() => validateDataIssueReport({ ...report, images: [{ data: png }] }), /must be JPEG/);
  assert.throws(() => validateDataIssueReport({ ...report, images: [{ data: "not base64!!" }] }), /Invalid image data/);
  assert.throws(() => validateDataIssueReport({ ...report, images: "nope" }), /Invalid images/);
  const one = { data: fakeJpeg().toString("base64") };
  assert.throws(
    () => validateDataIssueReport({ ...report, images: Array(MAX_IMAGES + 1).fill(one) }),
    /up to 4 images/
  );
  const huge = { data: fakeJpeg(MAX_IMAGE_BYTES).toString("base64") };
  assert.throws(() => validateDataIssueReport({ ...report, images: [huge] }), /too large/);
  const big = { data: fakeJpeg(Math.floor(MAX_TOTAL_IMAGE_BYTES / 3)).toString("base64") };
  assert.throws(() => validateDataIssueReport({ ...report, images: [big, big, big, big] }), /Images too large/);
});

test("if Discord rejects screenshots, the text report is resent without them", async () => {
  const validated = validateDataIssueReport({ ...report, images: [{ data: fakeJpeg().toString("base64") }] });
  const sent: FormData[] = [];
  const fetcher = (async (_url: string, init: RequestInit) => {
    sent.push(init.body as FormData);
    return new Response("{}", { status: sent.length === 1 ? 413 : 200 });
  }) as unknown as typeof fetch;
  const result = await sendDataIssueToDiscord(validated, "https://discord.test/webhook", fetcher);
  assert.equal(result.imagesDropped, 1);
  assert.equal(sent.length, 2);
  assert.equal(sent[1].get("files[2]"), null);
  const retried = JSON.parse(String(sent[1].get("payload_json")));
  assert.match(retried.embeds[0].fields.at(-1).value, /1 not delivered/);
});

test("request bodies over the cap are refused with 413", async () => {
  const body = Readable.from([Buffer.from(JSON.stringify({ padding: "x".repeat(64) }))]) as unknown as IncomingMessage;
  await assert.rejects(readJsonBody(body, 32), (error: Error & { statusCode?: number }) => error.statusCode === 413);
  const ok = Readable.from([Buffer.from('{"a":1}')]) as unknown as IncomingMessage;
  assert.deepEqual(await readJsonBody(ok, 32), { a: 1 });
});

test("Discord failures on text-only reports still surface as errors", async () => {
  const fetcher = (async () => new Response("down", { status: 500 })) as unknown as typeof fetch;
  await assert.rejects(sendDataIssueToDiscord(validateDataIssueReport(report), "https://discord.test/webhook", fetcher), /HTTP 500/);
});
