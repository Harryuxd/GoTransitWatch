/**
 * Records the last platform posted for each train on the public Union departures board, for
 * history only. Today's platform on a card never comes from here. Holds no rider data.
 */
import { Redis } from "@upstash/redis";
import { dateFromTransitTime, fetchUnionDepartures, normalizeTripNumber } from "./go-transit.js";
import { observationServiceDay } from "./station-observations.js";
import { decodeSwiftDate, encodeSwiftDate } from "./swift-date.js";

const PREFIX = "union-platforms:v1:";
/** At most one board request every two minutes. */
const CADENCE_SECONDS = 120;
const RETENTION_SECONDS = 9 * 86400;
const MAX_FEED_AGE_MS = 180_000;

export const unionPlatformsKey = (day: string): string => `${PREFIX}day:${day}`;
export type PlatformStore = Pick<Redis, "set" | "hgetall" | "hset" | "expire">;

export function unionPlatformRecordingEnabled(): boolean {
  return !/^(0|false|no|off)$/i.test((process.env.UNION_PLATFORM_HISTORY ?? "").trim());
}

function civilDate(value: unknown, now: Date): Date | null {
  if (typeof value !== "string" || !/^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}$/.test(value)) return null;
  const parsed = dateFromTransitTime(value, encodeSwiftDate(now));
  return parsed == null ? null : decodeSwiftDate(parsed);
}

/** Posted platforms by service day and trip number. Dashes and unknown shapes are skipped. */
export function postedPlatforms(feed: unknown, now = new Date()): Map<string, Record<string, string>> {
  const root = feed as { Metadata?: { TimeStamp?: unknown }; AllDepartures?: { Trip?: unknown } } | null;
  const updated = civilDate(root?.Metadata?.TimeStamp, now);
  const age = updated ? now.getTime() - updated.getTime() : Infinity;
  if (age > MAX_FEED_AGE_MS || age < -60_000) throw new Error("Union board is stale");
  const rows = root?.AllDepartures?.Trip;
  if (!Array.isArray(rows)) throw new Error("Invalid Union board");
  const days = new Map<string, Record<string, string>>();
  for (const row of rows as Array<Record<string, unknown>>) {
    const rawTrip = String(row?.TripNumber ?? "").trim();
    const trip = rawTrip ? normalizeTripNumber(rawTrip) : "";
    const platform = String(row?.Platform ?? "").trim().replace(/\s*[&/]\s*/g, " & ");
    const departs = civilDate(row?.Time, now);
    if (!trip || !departs || row?.ServiceType !== "T" || !/^\d{1,2}[A-Z]?( & \d{1,2}[A-Z]?)*$/.test(platform)) continue;
    const day = observationServiceDay(departs);
    days.set(day, { ...days.get(day), [trip]: platform });
  }
  return days;
}

/** Runs in the cron's background work; it must never delay or fail a rider's push. */
export async function collectUnionPlatforms(now = new Date(), open: () => PlatformStore = store): Promise<void> {
  if (!unionPlatformRecordingEnabled()) return;
  const client = open();
  if (!await client.set(`${PREFIX}cadence`, "1", { nx: true, ex: CADENCE_SECONDS })) return;
  for (const [day, platforms] of postedPlatforms(await fetchUnionDepartures(), now)) {
    const key = unionPlatformsKey(day);
    const saved = await client.hgetall<Record<string, unknown>>(key) ?? {};
    const changed = Object.fromEntries(Object.entries(platforms).filter(([trip, platform]) => String(saved[trip] ?? "") !== platform));
    if (!Object.keys(changed).length) continue;
    await client.hset(key, changed);
    await client.expire(key, RETENTION_SECONDS);
    console.log(`[union-platforms] day=${day} updated=${Object.keys(changed).length}`);
  }
}

function store(): PlatformStore {
  const url = process.env.UPSTASH_REDIS_REST_URL, token = process.env.UPSTASH_REDIS_REST_TOKEN;
  if (!url?.startsWith("https://") || !token) throw new Error("Union platform store unavailable");
  return new Redis({ url, token });
}
