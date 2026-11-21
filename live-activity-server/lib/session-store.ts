import { Redis } from "@upstash/redis";
import type { ContentState, LiveActivitySession, RegisterSessionBody } from "./types.js";
import { normalizeLocale } from "./i18n/index.js";

const SESSIONS_KEY = "live-activity:sessions";
const SESSION_PREFIX = "live-activity:session:";

function redis(): Redis {
  const url = process.env.UPSTASH_REDIS_REST_URL;
  const token = process.env.UPSTASH_REDIS_REST_TOKEN;
  if (!url || !token) {
    throw new Error("Upstash Redis is not configured");
  }
  return new Redis({ url, token });
}

export async function upsertSession(body: RegisterSessionBody): Promise<LiveActivitySession> {
  const client = redis();
  const now = Date.now();
  const existing = await getSession(body.sessionID);
  const session: LiveActivitySession = {
    ...body,
    locale: normalizeLocale(body.locale ?? existing?.locale),
    createdAt: existing?.createdAt ?? now,
    updatedAt: now,
    lastPushedAt: existing?.lastPushedAt ?? null,
    lastContentState: body.contentState,
    attentionHistory: mergeStopNotificationHistory(existing?.attentionHistory, body.stopNotificationHistory),
  };

  await client.set(`${SESSION_PREFIX}${body.sessionID}`, session);
  await client.sadd(SESSIONS_KEY, body.sessionID);
  return session;
}

/** Token rotation / foreground registration must not replay stops already announced by iOS. */
export function mergeStopNotificationHistory(
  existing: LiveActivitySession["attentionHistory"],
  local: RegisterSessionBody["stopNotificationHistory"]
): LiveActivitySession["attentionHistory"] {
  if (!local) return existing;
  return {
    ...existing,
    approachingStops: [...new Set([...(existing?.approachingStops ?? []), ...local.approachingStops])],
    arrivedStops: [...new Set([...(existing?.arrivedStops ?? []), ...local.arrivedStops])],
    ...(existing?.boarded || local.boarded ? { boarded: true } : {}),
  };
}

export async function getSession(sessionID: string): Promise<LiveActivitySession | null> {
  const client = redis();
  return client.get<LiveActivitySession>(`${SESSION_PREFIX}${sessionID}`);
}

export async function listActiveSessions(): Promise<LiveActivitySession[]> {
  const client = redis();
  const ids = (await client.smembers(SESSIONS_KEY)) ?? [];
  if (ids.length === 0) return [];

  const sessions = await Promise.all(ids.map((id) => getSession(id)));
  return sessions.filter((s): s is LiveActivitySession => s !== null);
}

export async function deleteSession(sessionID: string): Promise<void> {
  const client = redis();
  await client.del(`${SESSION_PREFIX}${sessionID}`);
  await client.srem(SESSIONS_KEY, sessionID);
}

/// JSON blob cache (trip timetable for a Live Activity session).
export async function cacheGet(key: string): Promise<unknown | null> {
  try {
    return await redis().get(key);
  } catch {
    return null;
  }
}

export async function cacheSet(key: string, value: unknown, ttlSeconds: number): Promise<void> {
  try {
    await redis().set(key, value, { ex: ttlSeconds });
  } catch {
    // Session Redis may be missing in local/dev — skip.
  }
}

export async function updateSessionAfterPush(
  sessionID: string,
  contentState: ContentState,
  attentionHistory?: LiveActivitySession["attentionHistory"],
  /** Set when the token only worked in the other APNs environment. */
  environment?: LiveActivitySession["environment"]
): Promise<void> {
  const session = await getSession(sessionID);
  if (!session) return;
  const updated: LiveActivitySession = {
    ...session,
    environment: environment ?? session.environment,
    lastContentState: contentState,
    lastPushedAt: Date.now(),
    updatedAt: Date.now(),
    attentionHistory: attentionHistory ?? session.attentionHistory,
  };
  const client = redis();
  await client.set(`${SESSION_PREFIX}${sessionID}`, updated);
}
