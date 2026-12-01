import { createHash } from "node:crypto";
import { Redis } from "@upstash/redis";
import { torontoParts } from "./swift-date.js";
import type { LiveActivitySession } from "./types.js";

/**
 * Daily Live Activity usage (Toronto days), kept 400 days: Activities started and ended,
 * distinct devices (HyperLogLog of a hashed device token, never the token) and pushes sent.
 * Logs on Hobby last ~30 min, so this is the only record of how many riders use it.
 */
const PREFIX = "live-activity:stats:";
const TTL_SECONDS = 400 * 86400;

function redis(): Redis {
  const url = process.env.UPSTASH_REDIS_REST_URL;
  const token = process.env.UPSTASH_REDIS_REST_TOKEN;
  if (!url || !token) throw new Error("Upstash Redis is not configured");
  return new Redis({ url, token });
}

export function statsDay(at: Date = new Date()): string {
  const p = torontoParts(at);
  return `${p.year}-${String(p.month).padStart(2, "0")}-${String(p.day).padStart(2, "0")}`;
}

/** One device per ordinary APNs token (falls back to the Activity's token). */
export function deviceKey(session: Pick<LiveActivitySession, "alertPushToken" | "pushToken">): string {
  return createHash("sha256").update((session.alertPushToken || session.pushToken).toLowerCase()).digest("hex").slice(0, 32);
}

/** Never let usage counting fail a rider's request or push. */
async function quietly(task: () => Promise<unknown>): Promise<void> {
  try { await task(); } catch (error) {
    console.error("[la-stats] write failed", error instanceof Error ? error.message : "Unknown error");
  }
}

export async function recordActivityStarted(session: LiveActivitySession, now = new Date()): Promise<void> {
  await quietly(async () => {
    const day = statsDay(now);
    const p = redis().pipeline();
    p.hincrby(`${PREFIX}${day}`, "started", 1);
    p.hincrby(`${PREFIX}${day}`, session.payload?.mode === "bus" ? "startedBus" : "startedTrain", 1);
    p.expire(`${PREFIX}${day}`, TTL_SECONDS);
    p.pfadd(`${PREFIX}${day}:devices`, deviceKey(session));
    p.expire(`${PREFIX}${day}:devices`, TTL_SECONDS);
    await p.exec();
  });
}

/** Ended Activities and pushes, batched into one call per minute from the poll. */
export async function recordPollUsage(counts: { pushed: number; ended: number }, now = new Date()): Promise<void> {
  if (!counts.pushed && !counts.ended) return;
  await quietly(async () => {
    const key = `${PREFIX}${statsDay(now)}`;
    const p = redis().pipeline();
    if (counts.pushed) p.hincrby(key, "pushes", counts.pushed);
    if (counts.ended) p.hincrby(key, "ended", counts.ended);
    p.expire(key, TTL_SECONDS);
    await p.exec();
  });
}

export async function recordActivityEndedByApp(now = new Date()): Promise<void> {
  await quietly(() => recordPollUsage({ pushed: 0, ended: 1 }, now));
}

export interface DailyActivityStats {
  day: string; started: number; startedTrain: number; startedBus: number; ended: number; pushes: number; devices: number;
}

export async function readDailyStats(days: number, now = new Date()): Promise<DailyActivityStats[]> {
  const client = redis();
  const list = Array.from({ length: Math.max(1, Math.min(days, 400)) }, (_, i) => statsDay(new Date(now.getTime() - i * 86400_000)));
  const p = client.pipeline();
  for (const day of list) { p.hgetall(`${PREFIX}${day}`); p.pfcount(`${PREFIX}${day}:devices`); }
  const results = await p.exec() as unknown[];
  return list.map((day, i) => {
    const row = (results[i * 2] ?? {}) as Record<string, number | string>;
    const n = (k: string) => Number(row[k] ?? 0);
    return { day, started: n("started"), startedTrain: n("startedTrain"), startedBus: n("startedBus"),
      ended: n("ended"), pushes: n("pushes"), devices: Number(results[i * 2 + 1] ?? 0) };
  });
}
