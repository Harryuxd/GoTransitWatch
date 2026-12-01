import { createHash } from "node:crypto";
import { Redis } from "@upstash/redis";
import type { AlertSubscription } from "./favourite-alerts.js";
const ANNOUNCEMENTS = "announcements:subscriptions";
const INDEX = "favourite-alerts:subscriptions";
const PREFIX = "favourite-alerts:device:";
const HISTORY = "favourite-alerts:delivered:";
const REJECTED = "favourite-alerts:rejected-token:";
const REJECTED_TTL_SECONDS = 180 * 86400;
export function alertRedis(): Redis {
  const url = process.env.UPSTASH_REDIS_REST_URL;
  const token = process.env.UPSTASH_REDIS_REST_TOKEN;
  if (!url || !token) throw new Error("Upstash Redis is not configured");
  return new Redis({ url, token });
}
export async function saveAlertSubscription(subscription: AlertSubscription): Promise<void> {
  const redis = alertRedis();
  // Keep only a revision tombstone on opt-out; no device token or preferences.
  const stored = (subscription.enabled || subscription.announcementsEnabled) ? subscription : {
    ...subscription, pushToken: "", lineCodes: [], stationCodes: [], busRouteCodes: [], deliveredFingerprints: [],
  };
  // Atomic revisions prevent an older in-flight POST from undoing an opt-out.
  await redis.eval(`
    local previous = redis.call('get', KEYS[1])
    if previous and cjson.decode(previous).revision > tonumber(ARGV[2]) then return 0 end
    redis.call('set', KEYS[1], ARGV[1], 'EX', 15552000)
    if ARGV[3] == '1' then redis.call('sadd', KEYS[2], ARGV[4])
    else redis.call('srem', KEYS[2], ARGV[4]) end
    if ARGV[5] == '1' then redis.call('sadd', KEYS[3], ARGV[4])
    else redis.call('srem', KEYS[3], ARGV[4]) end
    return 1
  `, [PREFIX + subscription.installationID, INDEX, ANNOUNCEMENTS], [
    JSON.stringify({ ...stored, updatedAt: Date.now() }), subscription.revision,
    subscription.enabled && (subscription.lineCodes.length || subscription.stationCodes.length || subscription.busRouteCodes?.length) ? "1" : "0", subscription.installationID, subscription.announcementsEnabled ? "1" : "0",
  ]);
}
export async function deleteAlertSubscription(id: string, revision?: number): Promise<void> {
  const redis = alertRedis();
  await redis.eval(`
    local previous = redis.call('get', KEYS[1])
    if previous and ARGV[2] ~= '' and cjson.decode(previous).revision ~= tonumber(ARGV[2]) then return 0 end
    redis.call('del', KEYS[1], KEYS[3])
    redis.call('srem', KEYS[2], ARGV[1])
    redis.call('srem', KEYS[4], ARGV[1])
    return 1
  `, [PREFIX + id, INDEX, HISTORY + id, ANNOUNCEMENTS], [id, revision ?? ""]);
}
export function pushTokenDigest(token: string): string {
  return createHash("sha256").update(token.trim().toLowerCase()).digest("hex");
}
/**
 * APNs rejected this token (410 / BadDeviceToken). Stop polling the record but keep its
 * delivery history, and remember the token so the next registration with it is refused and
 * the app asks iOS for a new one. Deleting everything made the phone re-register the same
 * dead token and resend its whole backlog every time it opened (2026-11-29).
 */
export async function rejectAlertSubscriptionToken(id: string, revision: number, token: string): Promise<void> {
  await alertRedis().eval(`
    local previous = redis.call('get', KEYS[1])
    if previous and cjson.decode(previous).revision ~= tonumber(ARGV[2]) then return 0 end
    redis.call('srem', KEYS[2], ARGV[1])
    redis.call('srem', KEYS[3], ARGV[1])
    redis.call('set', KEYS[4], ARGV[3], 'EX', tonumber(ARGV[4]))
    return 1
  `, [PREFIX + id, INDEX, ANNOUNCEMENTS, REJECTED + id], [id, revision, pushTokenDigest(token), REJECTED_TTL_SECONDS]);
}
export async function isRejectedPushToken(id: string, token: string): Promise<boolean> {
  if (!token) return false;
  return await alertRedis().get<string>(REJECTED + id) === pushTokenDigest(token);
}
export async function getAlertSubscription(id: string): Promise<AlertSubscription | null> {
  return alertRedis().get<AlertSubscription>(PREFIX + id);
}
export async function listAlertSubscriptions(): Promise<AlertSubscription[]> {
  return listSubscriptions(INDEX);
}
export async function listAnnouncementSubscriptions(): Promise<AlertSubscription[]> {
  return listSubscriptions(ANNOUNCEMENTS);
}
async function listSubscriptions(index: string): Promise<AlertSubscription[]> {
  const redis = alertRedis();
  const ids = await redis.smembers<string[]>(index);
  if (!ids.length) return [];
  // One MGET per 100 records: each Redis REST call costs ~4 ms of CPU in the minute cron.
  const records: Array<AlertSubscription | null> = [];
  for (let offset = 0; offset < ids.length; offset += 100) {
    const chunk = ids.slice(offset, offset + 100);
    records.push(...await redis.mget<Array<AlertSubscription | null>>(...chunk.map(id => PREFIX + id)));
  }
  const missing = ids.filter((_, i) => records[i] == null);
  if (missing.length) await redis.srem(index, missing[0], ...missing.slice(1));
  return records.filter((s): s is AlertSubscription => s != null);
}
export async function deliveredAlerts(id: string): Promise<string[]> {
  return await alertRedis().smembers<string[]>(HISTORY + id);
}
export async function recordDeliveredAlerts(id: string, fingerprints: string[]): Promise<void> {
  if (!fingerprints.length) return;
  const redis = alertRedis();
  await redis.sadd(HISTORY + id, fingerprints[0], ...fingerprints.slice(1));
  const subscription = await getAlertSubscription(id);
  const expiry = (subscription?.updatedAt ?? Date.now()) + 180 * 86400 * 1000;
  await redis.expire(HISTORY + id, Math.max(1, Math.ceil((expiry - Date.now()) / 1000)));
}
