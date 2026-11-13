/**
 * Rider "Report data issue" submissions → private team Discord channel.
 * The webhook URL lives only in DATA_ISSUE_DISCORD_WEBHOOK_URL; the app never sees it.
 */

import { Redis } from "@upstash/redis";

export interface DataIssueCategory { section: string; label: string }
export interface DataIssueSummaryField { name: string; value: string }
/** A rider screenshot, re-encoded as JPEG on device and stripped of metadata again here. */
export interface DataIssueImage { filename: string; data: Buffer }

export interface DataIssueReport {
  reportID: string;
  title: string;
  categories: DataIssueCategory[];
  details: string;
  summary: DataIssueSummaryField[];
  /** Full trip snapshot from the trip detail screen, attached as trip.json. */
  trip: unknown;
  /** Diagnostics log export, attached as diagnostics.txt. */
  diagnostics: string;
  /** Optional rider screenshots, attached as screenshot-N.jpg. */
  images: DataIssueImage[];
  app: { version: string; build: string; os: string; device: string };
}

const MAX_DETAILS = 2000;
const MAX_DIAGNOSTICS_BYTES = 512 * 1024;
const MAX_TRIP_BYTES = 128 * 1024;
/** Discord allows 10 files per message; trip.json + diagnostics.txt use two. */
export const MAX_IMAGES = 4;
export const MAX_IMAGE_BYTES = 1024 * 1024;
/**
 * Vercel rejects request bodies over 4.5 MB. 2.5 MB of JPEG is ~3.4 MB as base64,
 * leaving room for diagnostics and the trip snapshot.
 */
export const MAX_TOTAL_IMAGE_BYTES = 2.5 * 1024 * 1024;
export const MAX_REQUEST_BYTES = 4.5 * 1024 * 1024;
const PER_CLIENT_HOURLY_LIMIT = 8;
const GLOBAL_DAILY_LIMIT = 300;

function invalid(message: string): Error {
  return Object.assign(new Error(message), { statusCode: 400 });
}

function text(value: unknown, max: number): string {
  return typeof value === "string" ? value.trim().slice(0, max) : "";
}

/**
 * Drops EXIF/XMP (APP1), other APPn metadata and comments from a baseline JPEG, keeping
 * JFIF (APP0), ICC colour (APP2) and Adobe (APP14). Returns null when the bytes aren't a
 * well-formed JPEG header.
 */
export function stripJpegMetadata(input: Buffer): Buffer | null {
  if (input.length < 4 || input[0] !== 0xff || input[1] !== 0xd8) return null;
  const parts: Buffer[] = [input.subarray(0, 2)];
  let offset = 2;
  while (offset + 4 <= input.length) {
    if (input[offset] !== 0xff) return null;
    const marker = input[offset + 1];
    if (marker === 0xff) { offset += 1; continue; }
    if (marker === 0xda) {
      parts.push(input.subarray(offset));
      return Buffer.concat(parts);
    }
    if (marker === 0xd9) return null;
    if (marker === 0x01 || (marker >= 0xd0 && marker <= 0xd7)) {
      parts.push(input.subarray(offset, offset + 2));
      offset += 2;
      continue;
    }
    const end = offset + 2 + input.readUInt16BE(offset + 2);
    if (end < offset + 4 || end > input.length) return null;
    const isMetadata = marker === 0xe1 || (marker >= 0xe3 && marker <= 0xef && marker !== 0xee) || marker === 0xfe;
    if (!isMetadata) parts.push(input.subarray(offset, end));
    offset = end;
  }
  return null;
}

const BASE64 = /^[A-Za-z0-9+/]*={0,2}$/;

function validateImages(raw: unknown): DataIssueImage[] {
  if (raw === undefined || raw === null) return [];
  if (!Array.isArray(raw)) throw invalid("Invalid images");
  if (raw.length > MAX_IMAGES) throw invalid(`Attach up to ${MAX_IMAGES} images`);
  let total = 0;
  return raw.map((item, index) => {
    const data = (item ?? {}) as Record<string, unknown>;
    const encoded = typeof data.data === "string" ? data.data.replace(/\s/g, "") : "";
    if (!encoded || encoded.length % 4 !== 0 || !BASE64.test(encoded)) throw invalid("Invalid image data");
    if ((encoded.length / 4) * 3 > MAX_IMAGE_BYTES + 3) throw invalid("Image too large");
    const stripped = stripJpegMetadata(Buffer.from(encoded, "base64"));
    if (!stripped) throw invalid("Images must be JPEG");
    if (stripped.length > MAX_IMAGE_BYTES) throw invalid("Image too large");
    total += stripped.length;
    if (total > MAX_TOTAL_IMAGE_BYTES) throw invalid("Images too large");
    return { filename: `screenshot-${index + 1}.jpg`, data: stripped };
  });
}

export function validateDataIssueReport(raw: unknown): DataIssueReport {
  if (typeof raw !== "object" || raw === null) throw invalid("Invalid report");
  const b = raw as Record<string, unknown>;
  const categories = Array.isArray(b.categories)
    ? b.categories.slice(0, 20).map((c) => {
        const item = (c ?? {}) as Record<string, unknown>;
        return { section: text(item.section, 60), label: text(item.label, 120) };
      }).filter((c) => c.label)
    : [];
  if (categories.length === 0) throw invalid("Select at least one issue");
  const summary = Array.isArray(b.summary)
    ? b.summary.slice(0, 20).map((f) => {
        const item = (f ?? {}) as Record<string, unknown>;
        return { name: text(item.name, 60), value: text(item.value, 300) };
      }).filter((f) => f.name && f.value)
    : [];
  const diagnostics = typeof b.diagnostics === "string" ? b.diagnostics : "";
  if (Buffer.byteLength(diagnostics) > MAX_DIAGNOSTICS_BYTES) throw invalid("Diagnostics too large");
  if (Buffer.byteLength(JSON.stringify(b.trip ?? null)) > MAX_TRIP_BYTES) throw invalid("Trip snapshot too large");
  const app = (b.app ?? {}) as Record<string, unknown>;
  return {
    reportID: text(b.reportID, 64) || "unknown",
    title: text(b.title, 200) || "Data issue",
    categories,
    details: text(b.details, MAX_DETAILS),
    summary,
    trip: b.trip ?? null,
    diagnostics,
    images: validateImages(b.images),
    app: { version: text(app.version, 20), build: text(app.build, 20), os: text(app.os, 40), device: text(app.device, 60) },
  };
}

function clip(value: string, max: number): string {
  return value.length <= max ? value : `${value.slice(0, max - 1)}…`;
}

/**
 * Discord webhook body: one embed + trip.json / diagnostics.txt attachments, then any
 * screenshots. The first screenshot is shown as the embed image; the rest post as files.
 * `droppedImages` notes screenshots Discord refused so the text report still goes through.
 */
export function discordPayload(report: DataIssueReport, droppedImages = 0) {
  const grouped = new Map<string, string[]>();
  for (const c of report.categories) {
    const key = c.section || "Other";
    grouped.set(key, [...(grouped.get(key) ?? []), c.label]);
  }
  const issues = [...grouped.entries()]
    .map(([section, labels]) => `**${section}**\n${labels.map((l) => `• ${l}`).join("\n")}`)
    .join("\n");
  const description = clip(
    `${issues}\n\n**Rider notes**\n${report.details || "_None_"}`,
    4000
  );
  const fields = report.summary.slice(0, 18).map((f) => ({ name: clip(f.name, 250), value: clip(f.value, 1000), inline: true }));
  if (report.images.length > 0) {
    fields.push({ name: "Screenshots", value: `${report.images.length} attached`, inline: true });
  } else if (droppedImages > 0) {
    fields.push({ name: "Screenshots", value: `${droppedImages} not delivered (rejected by Discord)`, inline: true });
  }
  return {
    username: "Data issue reports",
    // Rider text must never ping the channel.
    allowed_mentions: { parse: [] as string[] },
    embeds: [{
      title: clip(report.title, 250),
      description,
      color: 0xF5A623,
      fields,
      ...(report.images[0] ? { image: { url: `attachment://${report.images[0].filename}` } } : {}),
      footer: { text: clip(`App ${report.app.version} (${report.app.build}) · ${report.app.os} · ${report.app.device} · ${report.reportID}`, 2000) },
      timestamp: new Date().toISOString(),
    }],
    attachments: [
      { id: 0, filename: "trip.json" },
      { id: 1, filename: "diagnostics.txt" },
      ...report.images.map((image, index) => ({ id: index + 2, filename: image.filename, description: `Rider screenshot ${index + 1}` })),
    ],
  };
}

/** Multipart body Discord expects: `payload_json` plus `files[n]` matching the attachment ids. */
export function discordForm(report: DataIssueReport, droppedImages = 0): FormData {
  const form = new FormData();
  form.append("payload_json", JSON.stringify(discordPayload(report, droppedImages)));
  form.append("files[0]", new Blob([JSON.stringify(report.trip, null, 2)], { type: "application/json" }), "trip.json");
  form.append("files[1]", new Blob([report.diagnostics || "(no diagnostics)"], { type: "text/plain" }), "diagnostics.txt");
  report.images.forEach((image, index) => {
    form.append(`files[${index + 2}]`, new Blob([new Uint8Array(image.data)], { type: "image/jpeg" }), image.filename);
  });
  return form;
}

async function postToDiscord(form: FormData, webhookURL: string, fetcher: typeof fetch): Promise<void> {
  const response = await fetcher(webhookURL, { method: "POST", body: form });
  if (!response.ok) {
    const body = await response.text().catch(() => "");
    throw new Error(`Discord webhook HTTP ${response.status}: ${body.slice(0, 200)}`);
  }
}

/**
 * Posts the report. If Discord rejects a report with screenshots, resends it without them
 * (noting how many were dropped) so the rider's text report is never lost to an image problem.
 */
export async function sendDataIssueToDiscord(
  report: DataIssueReport,
  webhookURL: string,
  fetcher: typeof fetch = fetch
): Promise<{ imagesDropped: number }> {
  try {
    await postToDiscord(discordForm(report), webhookURL, fetcher);
    return { imagesDropped: 0 };
  } catch (error) {
    if (report.images.length === 0) throw error;
    console.warn(`[data-issues] report=${report.reportID} retrying without ${report.images.length} images:`, error);
    await postToDiscord(discordForm({ ...report, images: [] }, report.images.length), webhookURL, fetcher);
    return { imagesDropped: report.images.length };
  }
}

function redisOrNull(): Redis | null {
  const url = process.env.UPSTASH_REDIS_REST_URL;
  const token = process.env.UPSTASH_REDIS_REST_TOKEN;
  return url && token ? new Redis({ url, token }) : null;
}

/** Caps spam if the shared app secret is extracted. Allows everything without Redis (dev). */
export async function reserveDataIssueSlot(clientKey: string, now = new Date()): Promise<boolean> {
  const client = redisOrNull();
  if (!client) return true;
  const hour = now.toISOString().slice(0, 13);
  const day = now.toISOString().slice(0, 10);
  const clientBucket = `data-issues:client:${clientKey}:${hour}`;
  const globalBucket = `data-issues:day:${day}`;
  const [perClient, global] = await Promise.all([client.incr(clientBucket), client.incr(globalBucket)]);
  await Promise.all([client.expire(clientBucket, 3600), client.expire(globalBucket, 86_400)]);
  return perClient <= PER_CLIENT_HOURLY_LIMIT && global <= GLOBAL_DAILY_LIMIT;
}
