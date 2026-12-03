import { collectStationEvents, PERFORMANCE_PREFIX } from './station-performance.js';
import { collectStationDirections } from './station-direction-performance.js';
import { Redis } from "@upstash/redis";
import catalog from "../fixtures/station-catalog.json" with { type: "json" };
import { dateFromTransitTime, extractNextServiceTrips, fetchActiveTrains, fetchFavouriteAlertFeeds, fetchNextService, resolvedPlatformFromTrip, tripPlatformIsActual } from "./go-transit.js";
import { parseFavouriteAlerts } from "./favourite-alerts.js";
import { decodeSwiftDate, encodeSwiftDate } from "./swift-date.js";
import { fetchScheduledDay, stationToday, type ScheduledStationDay } from "./station-schedule.js";
import { unionPlatformLogKey, unionPlatformsKey } from "./union-platforms.js";
import { buildTrainHistoryDay, buildTrainStopsDay, trainHistoryKey, trainStopsKey, type PlatformPosts } from "./train-history.js";
import { extractStopObservations, mergeObservation, observationKey, observationServiceDay, stationHistory, stationHistoryDaily, stationLive, summarizeServiceDay, type ObservedTrip, type Station, type StopObservation } from "./station-observations.js";

export const stationCatalog: Station[] = catalog;
interface PublicAlert { id: string; title: string; detail: string; lineCodes: string[]; stationCodes: string[] }
interface AlertSnapshot { updatedAt: string; alerts: PublicAlert[] }
interface PublicSnapshot { updatedAt: string | null; observations: StopObservation[]; alerts: PublicAlert[]; alertsUpdatedAt?: string }
const PREFIX = "station-dashboard:v1:";
const DAY = 86_400_000;
const RETENTION_SECONDS = 9 * 86400;
const EMPTY: PublicSnapshot = { updatedAt: null, observations: [], alerts: [] };

function redis(): Redis {
  const url = process.env.UPSTASH_REDIS_REST_URL, token = process.env.UPSTASH_REDIS_REST_TOKEN;
  if (!url?.startsWith("https://") || !token) throw new Error("Station data store unavailable");
  return new Redis({ url, token });
}
function sourceTimestamp(feed: unknown): string | null {
  const meta = (feed as { Metadata?: { TimeStamp?: string; Timestamp?: string } })?.Metadata;
  const raw = meta?.TimeStamp ?? meta?.Timestamp;
  if (!raw) return null;
  const swift = dateFromTransitTime(raw, encodeSwiftDate(new Date()));
  return swift == null ? null : decodeSwiftDate(swift).toISOString();
}

/** A successful request alone does not establish that the notice source is fresh. */
export function publicNoticeSnapshot(feeds: unknown[], now = new Date()): AlertSnapshot {
  if (!feeds.length) throw new Error("Public notice feeds unavailable");
  const times = feeds.map(sourceTimestamp);
  if (times.some(time => !time || now.getTime() - Date.parse(time) > 180_000 || Date.parse(time) - now.getTime() > 60_000)) throw new Error("Public notice feed is stale");
  const alerts = feeds.flatMap(parseFavouriteAlerts);
  return { updatedAt: (times as string[]).sort()[0], alerts: [...new Map(alerts.map(a => [a.fingerprint, {
    id: a.id, title: a.title, detail: a.detail ?? a.body,
    lineCodes: a.lineCodes, stationCodes: a.stationCodes,
  }])).values()] };
}

/**
 * Raw day records expire after RETENTION_SECONDS; each completed service day is first
 * summarized into a permanent rollup so long-term station, line and trip history survives.
 */
export async function rollupCompletedDays(client: Pick<Redis, "get" | "set" | "exists" | "hgetall">, now = new Date()): Promise<string[]> {
  const started = await client.get<string>(`${PREFIX}started-at`);
  if (!started) return [];
  const firstDay = observationServiceDay(new Date(started));
  const today = observationServiceDay(now);
  const days = [...new Set(Array.from({ length: 9 }, (_, index) => observationServiceDay(new Date(now.getTime() - index * DAY))))]
    .filter(day => day !== today && day >= firstDay);
  const written: string[] = [];
  for (const day of days) {
    const key = `${PREFIX}rollup:${day}`;
    if (await client.exists(key)) continue;
    const records = Object.values(await client.hgetall<Record<string, ObservedTrip>>(`${PREFIX}day:${day}`) ?? {});
    const schedule = await client.get<ScheduledStationDay>(`${PREFIX}schedule:${day}`);
    if (await client.set(key, summarizeServiceDay(records, day, now, schedule), { nx: true })) written.push(day);
  }
  if (written.length) console.log(`[station-dashboard] rolled up days=${written.join(",")}`);
  return written;
}

/**
 * Saves each completed day's train history once, from the detailed samples. Every day whose
 * samples are still stored is included, so the first run backfills. Never rewrites a saved day.
 * Per-stop delays go in their own record so the 30-day aggregate stays small.
 */
export async function saveCompletedTrainHistory(client: Pick<Redis, "get" | "set" | "exists" | "hgetall">, now = new Date()): Promise<string[]> {
  const started = await client.get<string>(`${PREFIX}started-at`);
  if (!started) return [];
  const firstDay = observationServiceDay(new Date(started)), today = observationServiceDay(now);
  const days = [...new Set(Array.from({ length: 9 }, (_, index) => observationServiceDay(new Date(now.getTime() - index * DAY))))]
    .filter(day => day !== today && day >= firstDay);
  const written: string[] = [];
  for (const day of days) {
    const key = trainHistoryKey(day);
    const stopsKey = trainStopsKey(day);
    const [hasHistory, hasStops] = await Promise.all([client.exists(key), client.exists(stopsKey)]);
    if (hasHistory && hasStops) continue;
    const records = Object.values(await client.hgetall<Record<string, ObservedTrip>>(`${PREFIX}day:${day}`) ?? {});
    if (!hasStops && records.length) {
      const posts = await client.hgetall<Record<string, PlatformPosts>>(unionPlatformLogKey(day)) ?? {};
      const stops = buildTrainStopsDay(records, day, now, posts);
      if (Object.keys(stops.trains).length) await client.set(stopsKey, stops, { nx: true });
    }
    if (hasHistory) continue;
    const platforms = await client.hgetall<Record<string, unknown>>(unionPlatformsKey(day)) ?? {};
    const history = buildTrainHistoryDay(records, day, now, platforms);
    if (!history.usable) {
      const schedule = await client.get<ScheduledStationDay>(`${PREFIX}schedule:${day}`);
      // No samples and no timetable: nothing is known about this day, so save nothing.
      if (!Object.values(schedule?.stations ?? {}).some(station => station.times.length > 0)) continue;
    }
    if (!await client.set(key, history, { nx: true })) continue;
    written.push(day);
    if (!history.usable) console.warn(`[train-history] no usable trains on day=${day} although trains were scheduled`);
  }
  if (written.length) console.log(`[train-history] saved days=${written.join(",")}`);
  return written;
}

/** Once per service day; a failed fetch retries after ten minutes rather than every poll. */
export async function storeTodaySchedule(client: Pick<Redis, "set" | "exists">, now = new Date()): Promise<boolean> {
  const day = observationServiceDay(now), key = `${PREFIX}schedule:${day}`;
  if (await client.exists(key) || !await client.set(`${PREFIX}schedule-cadence`, "1", { nx: true, ex: 600 })) return false;
  const schedule = await fetchScheduledDay(day, new Set(stationCatalog.map(s => s.code)), now);
  await client.set(key, schedule, { ex: RETENTION_SECONDS });
  await client.set(`${PERFORMANCE_PREFIX}schedule:${day}`, schedule, { ex: 35 * 86400 });
  console.log(`[station-dashboard] scheduled day=${day} stations=${Object.keys(schedule.stations).length}`);
  return true;
}

/**
 * Per-instance memory for once-a-day / once-an-hour bookkeeping. Fluid reuses the
 * instance across minute cron hits, so these skip Redis checks that almost always say
 * "already done". A cold instance simply checks Redis again; the Redis keys stay the
 * source of truth. Each Upstash command is billed, and this collector runs 1,440×/day.
 */
const collectorMemory = { startedAtWritten: false, nextRollupCheckAt: 0, nextHistoryCheckAt: 0, nextScheduleCheckAt: 0 };
const HOUR = 3_600_000;

/** Explicit 204 is the valid overnight empty board, not an unavailable train feed. */
export function publicTrainSnapshot(feed: unknown, stations: Station[], now = new Date()) {
  if (!feed) throw new Error("Public train feed unavailable");
  const root = feed as { ServiceataGlance?: { Trains?: unknown }; Trips?: { Trip?: unknown }; Metadata?: { ErrorCode?: string } };
  const errorCode = String(root.Metadata?.ErrorCode ?? "");
  if ((errorCode !== "204" && !Array.isArray(root?.ServiceataGlance?.Trains) && !Array.isArray(root?.Trips?.Trip)) ||
      (errorCode && !["200", "204"].includes(errorCode))) throw new Error("Invalid public train feed");
  const observations = extractStopObservations(feed, stations, now);
  const sourceAt = sourceTimestamp(feed) ?? observations.map(o => o.observedAt).sort().at(-1) ?? null;
  if (!sourceAt || now.getTime() - Date.parse(sourceAt) > 180_000 || Date.parse(sourceAt) - now.getTime() > 60_000) throw new Error("Public train feed is stale");
  return { observations, sourceAt };
}

/** Runs independently of saved trips. Only public operational feed fields are retained. */
export async function collectStationObservations(now = new Date()): Promise<void> {
  const client = redis();
  // The 50 s cadence key doubles as the overlap guard (a run takes a few seconds), so
  // there is no separate lock to take and release.
  if (!await client.set(`${PREFIX}cadence`, "1", { nx: true, ex: 50 })) return;
  const [feed, alertsResult] = await Promise.all([
    fetchActiveTrains().catch(() => null),
    fetchFavouriteAlertFeeds().then(feeds => publicNoticeSnapshot(feeds, now)).catch(() => null),
  ]);
  try {
    const { observations, sourceAt } = publicTrainSnapshot(feed, stationCatalog, now);
    try { await collectStationEvents(client, feed, stationCatalog, now); }
    catch (error) { console.error("[station-performance] collection failed", error); }
    try { await collectStationDirections(client, feed, stationCatalog, now); }
    catch (error) { console.error("[station-directions] collection failed", error); }
    // One read, one write and one expiry per service day instead of three calls per sighting.
    const byDay = new Map<string, typeof observations>();
    for (const next of observations) byDay.set(next.serviceDay, [...byDay.get(next.serviceDay) ?? [], next]);
    for (const [serviceDay, dayObservations] of byDay) {
      const key = `${PREFIX}day:${serviceDay}`;
      const fields = dayObservations.map(observationKey);
      const priors = await client.hmget<Record<string, ObservedTrip | null>>(key, ...fields) ?? {};
      const merged: Record<string, ObservedTrip> = {};
      dayObservations.forEach((next, i) => {
        // A trip seen twice in one feed merges into the same field, like the sequential loop did.
        merged[fields[i]] = mergeObservation(merged[fields[i]] ?? priors[fields[i]] ?? null, next);
      });
      await client.hset(key, merged);
      await client.expire(key, RETENTION_SECONDS);
    }
    if (!collectorMemory.startedAtWritten) {
      await client.set(`${PREFIX}started-at`, now.toISOString(), { nx: true });
      collectorMemory.startedAtWritten = true;
    }
    // Notices ride inside the snapshot; only a failed notice fetch reads the last good ones.
    const alerts = alertsResult?.alerts
      ?? (await client.get<PublicSnapshot>(`${PREFIX}snapshot`))?.alerts ?? [];
    await client.set(`${PREFIX}snapshot`, {
      updatedAt: sourceAt, observations, alerts, alertsUpdatedAt: alertsResult?.updatedAt,
    } satisfies PublicSnapshot, { ex: RETENTION_SECONDS });
    console.log(`[station-dashboard] collected stops=${observations.length}`);
  } catch (error) {
    // The train feed failed but notices are fresh: keep them current on their own key.
    if (alertsResult) await client.set(`${PREFIX}alerts`, alertsResult, { ex: RETENTION_SECONDS }).catch(() => undefined);
    throw error;
  }
  const t = now.getTime();
  if (t >= collectorMemory.nextRollupCheckAt) {
    collectorMemory.nextRollupCheckAt = t + HOUR;
    try { if (await client.set(`${PREFIX}rollup-cadence`, "1", { nx: true, ex: 3600 })) await rollupCompletedDays(client, now); }
    catch (error) { console.error("[station-dashboard] rollup failed", error); }
  }
  if (t >= collectorMemory.nextHistoryCheckAt) {
    collectorMemory.nextHistoryCheckAt = t + HOUR;
    try { if (await client.set(`${PREFIX}train-history-cadence`, "1", { nx: true, ex: 3600 })) await saveCompletedTrainHistory(client, now); }
    catch (error) { console.error("[train-history] save failed", error); }
  }
  if (t >= collectorMemory.nextScheduleCheckAt) {
    // Matches the 10-minute retry inside storeTodaySchedule; a new day is picked up within 10 min.
    collectorMemory.nextScheduleCheckAt = t + 10 * 60_000;
    try { await storeTodaySchedule(client, now); }
    catch (error) { console.error("[station-dashboard] schedule failed", error); }
  }
}

/** Notices normally ride in the snapshot; the alerts key only holds ones saved while the train feed was down. */
function newestAlerts(current: PublicSnapshot, stored: AlertSnapshot | null): { alerts: PublicAlert[]; alertsUpdatedAt: string | null } {
  const inSnapshot = current.alertsUpdatedAt ?? null;
  if (stored && (!inSnapshot || Date.parse(stored.updatedAt) > Date.parse(inSnapshot))) return { alerts: stored.alerts, alertsUpdatedAt: stored.updatedAt };
  return { alerts: current.alerts, alertsUpdatedAt: inSnapshot };
}

async function readStationDashboardUncached(now: Date) {
  let alertSnapshot: AlertSnapshot | null = null;
  let current = EMPTY, historyStartedAt: string | null = null, records: ObservedTrip[] = [], schedule: ScheduledStationDay | null = null;
  try {
    const client = redis();
    const days = [...new Set(Array.from({ length: 9 }, (_, index) => observationServiceDay(new Date(now.getTime() - index * DAY))))];
    const [stored, storedAlerts, started, todaySchedule, ...buckets] = await Promise.all([
      client.get<PublicSnapshot>(`${PREFIX}snapshot`), client.get<AlertSnapshot>(`${PREFIX}alerts`), client.get<string>(`${PREFIX}started-at`),
      client.get<ScheduledStationDay>(`${PREFIX}schedule:${observationServiceDay(now)}`),
      ...days.map(day => client.hgetall<Record<string, ObservedTrip>>(`${PREFIX}day:${day}`)),
    ]);
    current = stored as PublicSnapshot ?? EMPTY;
    alertSnapshot = storedAlerts as AlertSnapshot | null;
    historyStartedAt = started as string | null;
    schedule = todaySchedule as ScheduledStationDay | null;
    records = buckets.flatMap(bucket => Object.values(bucket ?? {})) as ObservedTrip[];
  } catch {
    // Catalog remains useful when no collection has run or storage is unavailable.
  }
  return {
    source: "Metrolinx" as const, updatedAt: current.updatedAt, historyStartedAt,
    stale: !current.updatedAt || now.getTime() - Date.parse(current.updatedAt) > 180_000,
    stations: stationCatalog.map(station => {
      const historyDaily = stationHistoryDaily(records, station.code, now);
      return { ...station,
        live: stationLive(current.observations, station.code, now), history: stationHistory(records, station.code, now),
        historyDaily, today: stationToday(schedule, station.code, historyDaily.at(-1)?.observedTrips ?? 0, now),
      };
    }), ...newestAlerts(current, alertSnapshot),
  };
}

type Dashboard = Awaited<ReturnType<typeof readStationDashboardUncached>>;
let dashboardCache: { at: number; credentials: string; value: Dashboard } | null = null;
let dashboardPending: { credentials: string; task: Promise<Dashboard> } | null = null;

/** Bound Redis fan-out across directory and different station detail URLs in one isolate. */
export async function readStationDashboard(now = new Date()): Promise<Dashboard> {
  // Configuration changes and tests without a store must never reuse a configured snapshot.
  const credentials = `${process.env.UPSTASH_REDIS_REST_URL ?? ""}|${process.env.UPSTASH_REDIS_REST_TOKEN ?? ""}`;
  const age = dashboardCache ? now.getTime() - dashboardCache.at : Infinity;
  if (dashboardCache?.credentials === credentials && age >= 0 && age < 15_000) return dashboardCache.value;
  if (dashboardPending?.credentials === credentials) return dashboardPending.task;
  const task = readStationDashboardUncached(now);
  const pending = { credentials, task };
  dashboardPending = pending;
  try {
    const value = await task;
    dashboardCache = { at: now.getTime(), credentials, value };
    return value;
  } finally {
    if (dashboardPending === pending) dashboardPending = null;
  }
}

export interface PublicDeparture {
  tripNumber: string; lineCode: string; destination: string; scheduledAt: string | null;
  expectedAt: string | null; status: string; platform: string | null; platformConfirmed: boolean;
}
const departureMemory = new Map<string, { at: number; value: { departures: PublicDeparture[]; departuresUpdatedAt: string | null } }>();
const pendingDepartures = new Map<string, Promise<{ departures: PublicDeparture[]; departuresUpdatedAt: string | null }>>();

export function parseStationDepartures(feed: unknown, now = new Date()): PublicDeparture[] {
  const reference = encodeSwiftDate(now);
  const parsed = extractNextServiceTrips(feed).map(trip => {
    const string = (field: string) => typeof trip[field] === "string" ? String(trip[field]).trim() : "";
    const scheduled = dateFromTransitTime(string("ScheduledDepartureTime") || string("ScheduledTime"), reference);
    const computed = dateFromTransitTime(string("ComputedDepartureTime") || string("EstimatedTime"), reference);
    // The public prediction must not advertise leaving earlier than the timetable.
    const expected = scheduled == null ? computed : Math.max(scheduled, computed ?? scheduled);
    const statusCode = string("DepartureStatus") || string("Status");
    const status = statusCode === "C" ? "Cancelled" : statusCode === "B" ? "Boarding" :
      scheduled != null && expected != null && expected - scheduled >= 60 ? "Delayed" : "Scheduled";
    const line = string("LineCode");
    return { tripNumber: string("TripNumber"), lineCode: line === "GT" ? "KI" : line,
      destination: string("DirectionName") || string("DestinationName") || string("LineName") || "GO train",
      scheduledAt: scheduled == null ? null : decodeSwiftDate(scheduled).toISOString(),
      expectedAt: expected == null ? null : decodeSwiftDate(expected).toISOString(), status,
      platform: resolvedPlatformFromTrip(trip), platformConfirmed: tripPlatformIsActual(trip),
    };
  });
  return [...new Map(parsed.filter(d => d.tripNumber).map(d => [`${d.tripNumber}|${d.scheduledAt}`, d])).values()]
    .sort((a, b) => (a.expectedAt ?? a.scheduledAt ?? "").localeCompare(b.expectedAt ?? b.scheduledAt ?? "")).slice(0, 30);
}

export async function stationDepartures(code: string, now = new Date()) {
  if (!stationCatalog.some(s => s.code === code)) throw Object.assign(new Error("Unknown station"), { statusCode: 404 });
  const memory = departureMemory.get(code);
  if (memory && now.getTime() - memory.at < 30_000) return memory.value;
  const pending = pendingDepartures.get(code);
  if (pending) return pending;
  const task = (async () => {
    let cached: { departures: PublicDeparture[]; departuresUpdatedAt: string | null } | null = null;
    try { cached = await redis().get(`${PREFIX}departures:${code}`); } catch { /* dev without Redis */ }
    if (cached) { departureMemory.set(code, { at: now.getTime(), value: cached }); return cached; }
    const feed = await fetchNextService(code);
    const metadata = (feed as { Metadata?: { ErrorCode?: string } }).Metadata;
    if (metadata?.ErrorCode && !["200", "204"].includes(String(metadata.ErrorCode))) throw new Error("Station departure feed unavailable");
    const nextService = (feed as { NextService?: { Lines?: unknown } }).NextService;
    if (!Array.isArray(nextService?.Lines) && String(metadata?.ErrorCode) !== "204") throw new Error("Malformed station departure feed");
    const value = { departures: parseStationDepartures(feed, now), departuresUpdatedAt: sourceTimestamp(feed) };
    departureMemory.set(code, { at: now.getTime(), value });
    try { await redis().set(`${PREFIX}departures:${code}`, value, { ex: 30 }); } catch { /* cache optional */ }
    return value;
  })();
  pendingDepartures.set(code, task);
  try { return await task; } finally { pendingDepartures.delete(code); }
}
