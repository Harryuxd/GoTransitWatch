/**
 * Rider "Report data issue" submissions → private team Discord channel.
 * The webhook URL lives only in DATA_ISSUE_DISCORD_WEBHOOK_URL; the app never sees it.
 */

import { Redis } from "@upstash/redis";

export interface DataIssueCategory { section: string; label: string }
export interface DataIssueSummaryField { name: string; value: string }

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
  app: { version: string; build: string; os: string; device: string };
}

const MAX_DETAILS = 2000;
const MAX_DIAGNOSTICS_BYTES = 512 * 1024;
const MAX_TRIP_BYTES = 128 * 1024;
const PER_CLIENT_HOURLY_LIMIT = 8;
const GLOBAL_DAILY_LIMIT = 300;

function invalid(message: string): Error {
  return Object.assign(new Error(message), { statusCode: 400 });
}

function text(value: unknown, max: number): string {
  return typeof value === "string" ? value.trim().slice(0, max) : "";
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
    app: { version: text(app.version, 20), build: text(app.build, 20), os: text(app.os, 40), device: text(app.device, 60) },
  };
}

function clip(value: string, max: number): string {
  return value.length <= max ? value : `${value.slice(0, max - 1)}…`;
}

/** Discord webhook body: one embed + trip.json / diagnostics.txt attachments. */
export function discordPayload(report: DataIssueReport) {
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
  return {
    username: "Data issue reports",
    // Rider text must never ping the channel.
    allowed_mentions: { parse: [] as string[] },
    embeds: [{
      title: clip(report.title, 250),
      description,
      color: 0xF5A623,
      fields: report.summary.slice(0, 18).map((f) => ({ name: clip(f.name, 250), value: clip(f.value, 1000), inline: true })),
      footer: { text: clip(`App ${report.app.version} (${report.app.build}) · ${report.app.os} · ${report.app.device} · ${report.reportID}`, 2000) },
      timestamp: new Date().toISOString(),
    }],
    attachments: [
      { id: 0, filename: "trip.json" },
      { id: 1, filename: "diagnostics.txt" },
    ],
  };
}

export async function sendDataIssueToDiscord(report: DataIssueReport, webhookURL: string): Promise<void> {
  const form = new FormData();
  form.append("payload_json", JSON.stringify(discordPayload(report)));
  form.append("files[0]", new Blob([JSON.stringify(report.trip, null, 2)], { type: "application/json" }), "trip.json");
  form.append("files[1]", new Blob([report.diagnostics || "(no diagnostics)"], { type: "text/plain" }), "diagnostics.txt");
  const response = await fetch(webhookURL, { method: "POST", body: form });
  if (!response.ok) {
    const body = await response.text().catch(() => "");
    throw new Error(`Discord webhook HTTP ${response.status}: ${body.slice(0, 200)}`);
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
