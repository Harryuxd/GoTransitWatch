import { Redis } from "@upstash/redis";
import type { AlertSubscription } from "./favourite-alerts.js";
const ANNOUNCEMENTS = "announcements:subscriptions";
const INDEX = "favourite-alerts:subscriptions";
const PREFIX = "favourite-alerts:device:";
const HISTORY = "favourite-alerts:delivered:";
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
    ...subscription, pushToken: "", lineCodes: [], stationCodes: [], deliveredFingerprints: [],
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
    subscription.enabled && (subscription.lineCodes.length || subscription.stationCodes.length) ? "1" : "0", subscription.installationID, subscription.announcementsEnabled ? "1" : "0",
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
  const records = await Promise.all(ids.map(async id => {
    const record = await redis.get<AlertSubscription>(PREFIX + id);
    if (!record) await redis.srem(index, id);
    return record;
  }));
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
