/**
 * Redis store for Live Activity push-to-start requests, indexed by start time.
 * One record per Live Activity session ID (`track-<tripID>`); re-registering replaces it.
 */

import { Redis } from "@upstash/redis";
import type { ScheduledStart, ScheduledStartBody } from "./types.js";
import { normalizeLocale } from "./i18n/index.js";

const INDEX_KEY = "live-activity:scheduled-starts";
const RECORD_PREFIX = "live-activity:scheduled-start:";

function redis(): Redis {
  const url = process.env.UPSTASH_REDIS_REST_URL;
  const token = process.env.UPSTASH_REDIS_REST_TOKEN;
  if (!url || !token) {
    throw new Error("Upstash Redis is not configured");
  }
  return new Redis({ url, token });
}

export async function upsertScheduledStart(body: ScheduledStartBody): Promise<ScheduledStart> {
  const client = redis();
  const record: ScheduledStart = { ...body, locale: normalizeLocale(body.locale), createdAt: Date.now(), attempts: 0 };
  await client.set(`${RECORD_PREFIX}${body.sessionID}`, record);
  await client.zadd(INDEX_KEY, { score: body.startAt, member: body.sessionID });
  return record;
}

export async function deleteScheduledStart(sessionID: string): Promise<void> {
  const client = redis();
  await client.del(`${RECORD_PREFIX}${sessionID}`);
  await client.zrem(INDEX_KEY, sessionID);
}

/** Records whose start time has passed, oldest first. */
export async function listDueScheduledStarts(nowSeconds: number, limit = 50): Promise<ScheduledStart[]> {
  const client = redis();
  const ids = await client.zrange<string[]>(INDEX_KEY, 0, nowSeconds, {
    byScore: true,
    offset: 0,
    count: limit,
  });
  if (!ids || ids.length === 0) return [];
  const records = await Promise.all(ids.map((id) => client.get<ScheduledStart>(`${RECORD_PREFIX}${id}`)));
  // Index entries whose record vanished are dropped so they stop matching every cycle.
  await Promise.all(
    ids.filter((_, index) => records[index] == null).map((id) => client.zrem(INDEX_KEY, id))
  );
  return records.filter((record): record is ScheduledStart => record !== null);
}

export async function recordScheduledStartAttempt(record: ScheduledStart): Promise<void> {
  await redis().set(`${RECORD_PREFIX}${record.sessionID}`, { ...record, attempts: record.attempts + 1 });
}
