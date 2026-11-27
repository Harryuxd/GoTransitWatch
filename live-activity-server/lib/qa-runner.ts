/** Shadow QA IO: daily plan, one tick per cron minute (no APNs), results in Redis. */

import { Redis } from "@upstash/redis";
import {
  extractActiveTrains,
  extractNextServiceTrips,
  fetchAllLines,
  fetchFavouriteAlertFeeds,
  fetchLineSchedule,
  findTripStopDictionaries,
  matchActiveTrain,
  resolvedPlatformFromTrip,
  snapToTripDay,
  stopCodesMatch,
  dateFromTransitTime,
  trackPlatformIsActual,
  trackPlatformLabel,
  tripDestinationArrivalTimes,
  tripNumbersMatch,
  tripOriginDepartureTimes,
  unionBoardPlatforms,
} from "./go-transit.js";
import { decidePush } from "./push-policy.js";
import { attentionUpdate, type AttentionHistory } from "./attention-policy.js";
import { currentFavouriteAlerts, deliverSubscriptionAlerts } from "./favourite-alert-poller.js";
import type { AlertSubscription, FavouriteAlert } from "./favourite-alerts.js";
import {
  classifyAlert,
  clock,
  discordSummary,
  evaluateTrip,
  isUnionBoarding,
  qaConfigFromEnv,
  qaLineVariants,
  sampleTrips,
  serviceMinuteToSwift,
  summarizeDay,
  trackingWindow,
  WINDOW_PLAN_MINUTE,
  windowEndSwift,
  type QAAlert,
  type QAConfig,
  type QAPlan,
  type QATick,
  type QATripPlan,
  type QATripResult,
  type QADaySummary,
} from "./qa-shadow.js";
import { observationServiceDay } from "./station-observations.js";
import { decodeSwiftDate, encodeSwiftDate } from "./swift-date.js";
import {
  buildContentState,
  canonicalPassengerCode,
  liveGOFeeds,
  refreshTripSnapshot,
  shouldEndSession,
  type GOFeedSources,
} from "./trip-updater.js";
import type { ContentState, TripSnapshot } from "./types.js";

const PREFIX = "qa:v1:";
const TTL_SECONDS = 14 * 86400;
const DAY_MS = 86_400_000;
const TICK_BUDGET_MS = 20_000;

export const qaKeys = {
  plan: (day: string) => `${PREFIX}plan:${day}`,
  state: (day: string) => `${PREFIX}state:${day}`,
  ticks: (day: string, id: string) => `${PREFIX}ticks:${day}:${id}`,
  results: (day: string) => `${PREFIX}day:${day}`,
  summary: (day: string) => `${PREFIX}summary:${day}`,
};

/** Redis subset used here, so tests can pass an in-memory store. */
export interface QAStore {
  get<T>(key: string): Promise<T | null>;
  set(key: string, value: unknown, opts?: { nx?: boolean; ex?: number }): Promise<unknown>;
  hgetall<T extends Record<string, unknown>>(key: string): Promise<T | null>;
  hset(key: string, values: Record<string, unknown>): Promise<unknown>;
  rpush(key: string, ...values: unknown[]): Promise<unknown>;
  lrange<T>(key: string, start: number, end: number): Promise<T[]>;
  expire(key: string, seconds: number): Promise<unknown>;
}

interface QATripState {
  pushed: ContentState | null;
  pushedAt: number | null;
  latestArrival: number | null;
  ticks: number;
  done: boolean;
  skipped?: boolean;
  /** Same history a real session keeps between pushes. */
  attention?: AttentionHistory;
  /** Service-alert fingerprints a rider favouriting this line and its stations already has. */
  serviceSeen?: string[];
}

export interface QADeps {
  store: QAStore;
  feeds: GOFeedSources;
  fetchAllLines: (date: string) => Promise<unknown>;
  fetchLineSchedule: (date: string, lineCode: string, direction: string) => Promise<unknown>;
  config: QAConfig;
  notify?: (summary: QADaySummary) => Promise<void>;
  /** GO service + information alert feeds; omitted means favourite alerts are not shadowed. */
  serviceAlerts?: () => Promise<unknown[]>;
}

export function qaShadowEnabled(env: Record<string, string | undefined> = process.env): boolean {
  return env.QA_SHADOW === "1";
}

function redisStore(): QAStore {
  const url = process.env.UPSTASH_REDIS_REST_URL, token = process.env.UPSTASH_REDIS_REST_TOKEN;
  if (!url || !token) throw new Error("QA store unavailable");
  return new Redis({ url, token }) as unknown as QAStore;
}

async function postDiscordSummary(summary: QADaySummary): Promise<void> {
  if (process.env.QA_DISCORD_SUMMARY !== "1") return;
  const webhook = process.env.QA_DISCORD_WEBHOOK_URL?.trim() || process.env.DATA_ISSUE_DISCORD_WEBHOOK_URL?.trim();
  if (!webhook) return;
  const response = await fetch(webhook, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ content: discordSummary(summary), allowed_mentions: { parse: [] } }),
    signal: AbortSignal.timeout(10_000),
  });
  if (!response.ok) throw new Error(`Discord webhook HTTP ${response.status}`);
}

export function defaultQADeps(): QADeps {
  return {
    store: redisStore(), feeds: liveGOFeeds, fetchAllLines, fetchLineSchedule, config: qaConfigFromEnv(),
    notify: postDiscordSummary, serviceAlerts: fetchFavouriteAlertFeeds,
  };
}

/** One fetch per feed (and per stop / trip) per tick, however many sampled trips need it. */
export function sharedFeeds(feeds: GOFeedSources): GOFeedSources & { requests: () => number } {
  const memo = new Map<string, Promise<unknown>>();
  let requests = 0;
  const once = (key: string, load: () => Promise<unknown>) => {
    let task = memo.get(key);
    if (!task) {
      requests += 1;
      task = load();
      memo.set(key, task);
    }
    return task;
  };
  return {
    nextService: code => once(`ns:${code}`, () => feeds.nextService(code)),
    tripSchedule: (departure, trip) => once(`trip:${Math.floor(departure / 86400)}:${trip}`, () => feeds.tripSchedule(departure, trip)),
    activeTrains: () => once("glance", () => feeds.activeTrains()),
    unionDepartures: () => once("union", () => feeds.unionDepartures()),
    requests: () => requests,
  };
}

async function ensurePlan(deps: QADeps, day: string, now: Date): Promise<QAPlan | null> {
  const existing = await deps.store.get<QAPlan>(qaKeys.plan(day));
  if (existing) return existing;
  const nowSwift = encodeSwiftDate(now);
  const windowed = deps.config.window != null;
  const end = windowEndSwift({ day, config: deps.config });
  if (end != null && nowSwift >= end) return null;
  if (!await deps.store.set(`${PREFIX}plan-cadence:${day}`, "1", { nx: true, ex: 600 })) return null;
  const date = day.replaceAll("-", "");
  const variants = qaLineVariants(await deps.fetchAllLines(date), deps.config.busRoutes);
  const schedules = await Promise.allSettled(variants.map(v => deps.fetchLineSchedule(date, v.lineCode, v.direction)));
  const fetched = variants.flatMap((variant, i) => {
    const result = schedules[i];
    return result.status === "fulfilled" ? [{ variant, schedule: result.value }] : [];
  });
  const plan: QAPlan = {
    version: 1, day, createdAt: now.toISOString(), config: deps.config,
    missing: variants.filter((_, i) => schedules[i].status === "rejected").map(v => `${v.lineCode} ${v.direction}`),
    // Windowed days only sample trips whose tracking has not started, so none are skipped as late.
    trips: sampleTrips(day, fetched, deps.config, windowed ? nowSwift : null),
  };
  if (!plan.trips.length) throw new Error("No QA trips sampled");
  await deps.store.set(qaKeys.plan(day), plan, { nx: true, ex: TTL_SECONDS });
  // A deploy mid-day must not grade trips whose window started before we existed.
  const late = Object.fromEntries(plan.trips
    .filter(t => trackingWindow(t, null).start < nowSwift - 120)
    .map(t => [t.id, { pushed: null, pushedAt: null, latestArrival: null, ticks: 0, done: true, skipped: true } satisfies QATripState]));
  if (Object.keys(late).length) await deps.store.hset(qaKeys.state(day), late);
  await deps.store.expire(qaKeys.state(day), TTL_SECONDS);
  console.log(`[qa] planned day=${day} trips=${plan.trips.length} lateSkipped=${Object.keys(late).length} missing=${plan.missing.join(",") || "none"}` +
    (windowed ? ` window=${deps.config.window!.start ?? "first"}-${deps.config.window!.end ?? "last"}` : ""));
  return (await deps.store.get<QAPlan>(qaKeys.plan(day))) ?? plan;
}

function phaseOf(state: ContentState, fromCode: string): QATick["phase"] {
  if (state.statusLabel === "Arrived" || (state.stopCodes.length > 1 && state.lastPassedIndex >= state.stopCodes.length - 1)) return "arrived";
  const from = state.stopCodes.findIndex(code => canonicalPassengerCode(code) === canonicalPassengerCode(fromCode));
  return from >= 0 && state.lastPassedIndex >= from ? "onboard" : "pre";
}

export function nextServiceRows(data: unknown, stopCode?: string): Array<Record<string, unknown>> {
  return extractNextServiceTrips(data, stopCode);
}

async function observations(trip: QATripPlan, feeds: GOFeedSources, nowSwift: number): Promise<Pick<QATick, "glance" | "ns" | "union" | "sched">> {
  const payload = trip.payload;
  const preDeparture = nowSwift < payload.departureDate + 20 * 60;
  const [glanceRaw, nsRaw, unionRaw, schedRaw] = await Promise.all([
    trip.mode === "train" ? feeds.activeTrains().catch(() => null) : null,
    preDeparture || trip.mode === "train" ? feeds.nextService(payload.fromCode).catch(() => null) : null,
    isUnionBoarding(trip) && preDeparture ? feeds.unionDepartures().catch(() => null) : null,
    trip.mode === "train" ? feeds.tripSchedule(payload.departureDate, trip.tripNumber).catch(() => null) : null,
  ]);
  const train = glanceRaw ? matchActiveTrain(extractActiveTrains(glanceRaw), payload) : null;
  const nsTrip = nextServiceRows(nsRaw, payload.fromCode).find(t => tripNumbersMatch(t.TripNumber as string | undefined, trip.tripNumber));
  const nsTime = (raw: unknown) => snapToTripDay(dateFromTransitTime(typeof raw === "string" ? raw : null, payload.departureDate), payload.departureDate);
  const stops = schedRaw ? findTripStopDictionaries(schedRaw) : [];
  const fromStop = stops.find(s => stopCodesMatch(String(s.Code ?? ""), payload.fromCode));
  const toStop = stops.find(s => stopCodesMatch(String(s.Code ?? ""), payload.toCode));
  const fromTimes = fromStop ? tripOriginDepartureTimes(fromStop, payload.departureDate) : null;
  const toTimes = toStop ? tripDestinationArrivalTimes(toStop, payload.departureDate) : null;
  const str = (v: unknown) => (typeof v === "string" && v.trim() ? v.trim() : null);
  return {
    glance: train ? {
      at: str(train.AtStationCode), prev: str(train.PrevStopCode), next: str(train.NextStopCode),
      moving: typeof train.IsInMotion === "boolean" ? train.IsInMotion : null,
      delay: typeof train.DelaySeconds === "number" ? train.DelaySeconds : null,
    } : null,
    ns: nsTrip ? {
      sched: nsTime(nsTrip.ScheduledDepartureTime ?? nsTrip.ScheduledTime),
      computed: nsTime(nsTrip.ComputedDepartureTime ?? nsTrip.EstimatedTime),
      status: str(nsTrip.DepartureStatus ?? nsTrip.Status),
      platform: resolvedPlatformFromTrip(nsTrip),
      actual: str(nsTrip.ActualPlatform),
    } : null,
    union: unionRaw ? unionBoardPlatforms(unionRaw).get(trip.tripNumber.replace(/^0+(?=.)/, "").toUpperCase()) ?? null : null,
    sched: fromStop || toStop ? {
      dep: snapToTripDay(fromTimes?.scheduled ?? null, payload.departureDate),
      depComputed: snapToTripDay(fromTimes?.computed ?? null, payload.departureDate),
      arr: snapToTripDay(toTimes?.scheduled ?? null, payload.departureDate, true),
      arrComputed: snapToTripDay(toTimes?.computed ?? null, payload.departureDate, true),
      track: fromStop ? trackPlatformLabel(fromStop) : null,
      trackActual: fromStop ? trackPlatformIsActual(fromStop) : false,
    } : null,
  };
}

/**
 * What `deliverSubscriptionAlerts` would send a rider who favourited this line and its two
 * stations. The first look is a baseline: alerts already posted are ones the rider has seen.
 */
async function shadowServiceAlerts(trip: QATripPlan, state: QATripState | undefined, alerts: FavouriteAlert[] | null): Promise<{ alerts: QAAlert[]; seen: string[] | undefined }> {
  if (!alerts) return { alerts: [], seen: state?.serviceSeen };
  if (!state?.serviceSeen) return { alerts: [], seen: alerts.map(a => a.fingerprint) };
  const subscription: AlertSubscription = {
    installationID: trip.payload.id, pushToken: "", environment: "production", enabled: true,
    lineCodes: [trip.lineCode], stationCodes: [trip.payload.fromCode, trip.payload.toCode], deliveredFingerprints: [], revision: 1,
  };
  let sent: { title: string; body: string } | null = null;
  const recorded: string[] = [];
  await deliverSubscriptionAlerts(subscription, alerts, {
    delivered: async () => state.serviceSeen!,
    send: async push => { sent = { title: push.title, body: push.body }; },
    record: async (_, fingerprints) => { recorded.push(...fingerprints); },
  });
  const pushed = sent as { title: string; body: string } | null;
  return {
    alerts: pushed ? [{ kind: "service-alert", title: pushed.title, body: pushed.body, quiet: false, platform: null, delay: null }] : [],
    seen: [...new Set([...state.serviceSeen, ...recorded])].slice(-300),
  };
}

/** The same refresh → buildContentState → attention + push decision the poll runner makes, minus APNs. */
async function shadowTick(
  trip: QATripPlan, state: QATripState | undefined, feeds: GOFeedSources, nowMs: number, serviceAlerts: () => Promise<FavouriteAlert[] | null>
): Promise<{ tick: QATick; state: QATripState }> {
  const previous = state?.pushed ?? null;
  const observedAt = encodeSwiftDate(new Date(nowMs));
  const snapshot: TripSnapshot = await refreshTripSnapshot(trip.payload, previous, feeds);
  const content: ContentState = {
    ...buildContentState(snapshot, trip.payload, "tracking", previous?.lastPassedIndex ?? -1),
    observedAt,
  };
  const ended = shouldEndSession(trip.payload, snapshot, "tracking");
  // A real session starts from the state the app registered; the first shadow tick stands in for it.
  const attention = ended ? null : attentionUpdate(previous ?? content, content, trip.payload, state?.attention ?? {},
    observedAt, undefined, snapshot.isUnverifiedGhost ?? false);
  const fresh = state?.pushedAt == null || nowMs - state.pushedAt >= 60_000;
  const push = !ended && (decidePush(previous, content, nowMs).shouldPush || Boolean(attention?.alert) || fresh);
  const service = await shadowServiceAlerts(trip, state, await serviceAlerts());
  const raw = await observations(trip, feeds, observedAt);
  const next = content.lastPassedIndex + 1;
  const tick: QATick = {
    t: observedAt,
    status: content.statusLabel,
    detail: content.statusDetail,
    dep: content.departureDate,
    arr: content.arrivalDate,
    platform: content.fromPlatformText,
    confirmed: content.fromPlatformConfirmed ?? null,
    last: content.lastPassedIndex,
    nextStop: next >= 0 && next < content.stopCodes.length ? content.stopCodes[next] : null,
    phase: phaseOf(content, trip.payload.fromCode),
    push,
    ended,
    live: snapshot.hasLiveUpdate !== false,
    stopTimes: Array.isArray(content.stopTimes) && content.stopTimes.length > 0,
    ...raw,
    alerts: [...(attention?.alert ? [classifyAlert(attention.alert, trip.payload)] : []), ...service.alerts],
  };
  return {
    tick,
    state: {
      pushed: push ? content : previous,
      pushedAt: push ? nowMs : state?.pushedAt ?? null,
      latestArrival: Math.max(content.arrivalDate, state?.latestArrival ?? 0),
      ticks: (state?.ticks ?? 0) + 1,
      done: false,
      // Like updateSessionAfterPush: history only advances when the update would have gone out.
      attention: push && attention ? attention.history : state?.attention ?? {},
      ...(service.seen ? { serviceSeen: service.seen } : {}),
    },
  };
}

async function finalize(deps: QADeps, day: string, trip: QATripPlan, state: QATripState | undefined, now: Date, cutAt: number | null = null): Promise<QATripResult> {
  const ticks = state?.ticks ? await deps.store.lrange<QATick>(qaKeys.ticks(day, trip.id), 0, -1) : [];
  const result = evaluateTrip(trip, ticks, now);
  if (cutAt != null) result.findings.push({ rule: "window-end", severity: "info", at: cutAt, message: `Still running at the QA window end (${clock(cutAt)}); graded on what was recorded` });
  await deps.store.hset(qaKeys.results(day), { [trip.id]: result });
  await deps.store.expire(qaKeys.results(day), TTL_SECONDS);
  await deps.store.hset(qaKeys.state(day), { [trip.id]: { ...(state ?? { pushed: null, pushedAt: null, latestArrival: null, ticks: 0 }), pushed: null, done: true } });
  console.log(`[qa] #${trip.tripNumber} ${trip.lineCode} ${trip.direction} verdict=${result.verdict} findings=${result.findings.map(f => `${f.rule}:${f.severity}`).join(",") || "none"}`);
  return result;
}

export interface QATickResult { day: string | null; active: number; recorded: number; finalized: number; overCap: number; requests: number; ms: number; skipped?: string }

/**
 * Scope labels assume line-wide alerts list no stops. Log any alert listing more than 9,
 * once per instance, so a change in how GO fills `Stops` shows up before labels read "[Union +12]".
 */
const loggedWideAlerts = new Set<string>();
export function logWideStopAlerts(alerts: FavouriteAlert[]): FavouriteAlert[] {
  for (const alert of alerts) {
    if (alert.stationCodes.length > 9 && !loggedWideAlerts.has(alert.fingerprint)) {
      loggedWideAlerts.add(alert.fingerprint);
      console.info(`[qa] alert lists ${alert.stationCodes.length} stops, label will read "+${alert.stationCodes.length - 1}": ${alert.id}`);
    }
  }
  return alerts;
}

/** One fetch of GO's alert feeds per QA tick, only if a trip needs it; failures skip favourite alerts for the tick. */
function onceServiceAlerts(deps: QADeps): () => Promise<FavouriteAlert[] | null> {
  let task: Promise<FavouriteAlert[] | null> | null = null;
  return () => task ??= (deps.serviceAlerts ? deps.serviceAlerts().then(currentFavouriteAlerts).then(logWideStopAlerts) : Promise.resolve(null))
    .catch(error => {
      console.warn("[qa] service alert feeds unavailable", error instanceof Error ? error.message : error);
      return null;
    });
}

async function tickDay(
  deps: QADeps, plan: QAPlan, now: Date, deadline: number, serviceAlerts: () => Promise<FavouriteAlert[] | null> = onceServiceAlerts(deps)
): Promise<Omit<QATickResult, "day" | "ms" | "skipped">> {
  const { store } = deps;
  const day = plan.day;
  const nowMs = now.getTime(), nowSwift = encodeSwiftDate(now);
  const states = (await store.hgetall<Record<string, QATripState>>(qaKeys.state(day))) ?? {};
  const end = windowEndSwift(plan);
  const pastEnd = end != null && nowSwift >= end;
  const active: QATripPlan[] = [], due: QATripPlan[] = [], cut = new Set<string>();
  for (const trip of plan.trips) {
    const state = states[trip.id];
    if (state?.done) continue;
    const window = trackingWindow(trip, state?.latestArrival ?? null);
    if (pastEnd) {
      // Window over: shadow nothing more; grade everything outstanding now.
      due.push(trip);
      if (state?.ticks && nowSwift <= window.end) cut.add(trip.id);
      continue;
    }
    if (nowSwift < window.start) continue;
    (nowSwift > window.end ? due : active).push(trip);
  }
  const capped = active.slice(0, deps.config.maxActive);
  const feeds = sharedFeeds(deps.feeds);
  let recorded = 0;
  await Promise.all(capped.map(async trip => {
    const work = shadowTick(trip, states[trip.id], feeds, nowMs, serviceAlerts);
    const timeout = new Promise<null>(resolve => setTimeout(() => resolve(null), Math.max(0, deadline - Date.now())));
    try {
      const outcome = await Promise.race([work, timeout]);
      if (!outcome) { console.warn(`[qa] #${trip.tripNumber} tick timed out`); return; }
      await store.rpush(qaKeys.ticks(day, trip.id), outcome.tick);
      if (outcome.state.ticks === 1) await store.expire(qaKeys.ticks(day, trip.id), TTL_SECONDS);
      await store.hset(qaKeys.state(day), { [trip.id]: outcome.state });
      states[trip.id] = outcome.state;
      recorded += 1;
    } catch (error) {
      console.error(`[qa] #${trip.tripNumber} tick failed`, error instanceof Error ? error.message : error);
    }
  }));
  for (const trip of due) {
    if (Date.now() > deadline) break;
    await finalize(deps, day, trip, states[trip.id], now, cut.has(trip.id) ? end : null);
    states[trip.id] = { ...(states[trip.id] ?? { pushed: null, pushedAt: null, latestArrival: null, ticks: 0 }), done: true };
  }

  if (plan.trips.every(trip => states[trip.id]?.done)) {
    const results = (await store.hgetall<Record<string, QATripResult>>(qaKeys.results(day))) ?? {};
    const skipped = new Set(plan.trips.filter(t => states[t.id]?.skipped).map(t => t.id));
    const summary = summarizeDay(plan, results, skipped, true, now);
    if (await store.set(qaKeys.summary(day), summary, { nx: true, ex: TTL_SECONDS })) {
      console.log(`[qa] day=${day} final pass=${summary.verdicts.pass} warn=${summary.verdicts.warn} fail=${summary.verdicts.fail} inconclusive=${summary.verdicts.inconclusive}`);
      await deps.notify?.(summary).catch(error => console.error("[qa] summary notification failed", error instanceof Error ? error.message : error));
    }
  }
  return { active: active.length, recorded, finalized: due.length, overCap: Math.max(0, active.length - capped.length), requests: feeds.requests() };
}

/** Runs at most once per ~minute across cron hits and follow-ups; time-boxed so it never holds the poll. */
export async function runShadowQATick(deps: QADeps = defaultQADeps(), now = new Date()): Promise<QATickResult> {
  const started = Date.now();
  const empty = { day: null, active: 0, recorded: 0, finalized: 0, overCap: 0, requests: 0 };
  if (!await deps.store.set(`${PREFIX}cadence`, "1", { nx: true, ex: 50 })) return { ...empty, ms: 0, skipped: "cadence" };
  const deadline = started + TICK_BUDGET_MS;
  const today = observationServiceDay(now);
  const yesterday = observationServiceDay(new Date(now.getTime() - DAY_MS));
  const tomorrow = observationServiceDay(new Date(now.getTime() + DAY_MS));
  // Windowed: plan (and start shadowing) the next service day before the 04:00 rollover.
  const early = deps.config.window != null && encodeSwiftDate(now) >= serviceMinuteToSwift(tomorrow, WINDOW_PLAN_MINUTE);
  let total = { ...empty, day: today as string | null };
  const serviceAlerts = onceServiceAlerts(deps);
  for (const day of early ? [yesterday, today, tomorrow] : [yesterday, today]) {
    if (await deps.store.get(qaKeys.summary(day))) continue;
    const plan = day === yesterday ? await deps.store.get<QAPlan>(qaKeys.plan(day)) : await ensurePlan(deps, day, now);
    if (!plan) continue;
    const result = await tickDay(deps, plan, now, deadline, serviceAlerts);
    total = {
      day: today, active: total.active + result.active, recorded: total.recorded + result.recorded,
      finalized: total.finalized + result.finalized, overCap: total.overCap + result.overCap, requests: total.requests + result.requests,
    };
  }
  const ms = Date.now() - started;
  if (total.active || total.finalized) console.log(`[qa] tick day=${today} active=${total.active} recorded=${total.recorded} finalized=${total.finalized} overCap=${total.overCap} metrolinx=${total.requests} ms=${ms}`);
  return { ...total, ms };
}

const iso = (swift: number | null | undefined) => (swift == null ? null : decodeSwiftDate(swift).toISOString());

export async function readQAReport(day: string, tripID: string | null, store: QAStore = redisStore(), now = new Date()) {
  const [plan, states, results, summary] = await Promise.all([
    store.get<QAPlan>(qaKeys.plan(day)),
    store.hgetall<Record<string, QATripState>>(qaKeys.state(day)),
    store.hgetall<Record<string, QATripResult>>(qaKeys.results(day)),
    store.get<QADaySummary>(qaKeys.summary(day)),
  ]);
  if (!plan) return null;
  const stateMap = states ?? {}, resultMap = results ?? {};
  const nowSwift = encodeSwiftDate(now);
  const skipped = new Set(plan.trips.filter(t => stateMap[t.id]?.skipped).map(t => t.id));
  const trips = await Promise.all(plan.trips.filter(t => !tripID || t.id === tripID || t.tripNumber === tripID).map(async trip => {
    const state = stateMap[trip.id];
    const window = trackingWindow(trip, state?.latestArrival ?? null);
    const status = state?.skipped ? "skipped" : state?.done ? "done" : nowSwift >= window.start ? "tracking" : "scheduled";
    let result: QATripResult | null = resultMap[trip.id] ?? null;
    let ticks: QATick[] | undefined;
    if (tripID) {
      ticks = await store.lrange<QATick>(qaKeys.ticks(day, trip.id), 0, -1);
      if (!result && ticks.length) result = evaluateTrip(trip, ticks, now);
    }
    return {
      id: trip.id, mode: trip.mode, lineCode: trip.lineCode, direction: trip.direction, tripNumber: trip.tripNumber,
      bucket: trip.bucket, from: trip.payload.fromCode, to: trip.payload.toCode,
      departure: iso(trip.payload.departureDate), arrival: iso(trip.payload.arrivalDate),
      status, ticks: state?.ticks ?? 0, verdict: result?.verdict ?? null,
      provisional: Boolean(result && !resultMap[trip.id]),
      findings: result?.findings.map(f => ({ ...f, at: iso(f.at) })) ?? [],
      stats: result ? {
        ...result.stats,
        firstDepartedShownAt: iso(result.stats.firstDepartedShownAt), trainLeftAt: iso(result.stats.trainLeftAt), actualArrivalAt: iso(result.stats.actualArrivalAt),
      } : null,
      ...(ticks ? { timeline: ticks.map(t => ({ ...t, t: iso(t.t), dep: iso(t.dep), arr: iso(t.arr) })) } : {}),
    };
  }));
  return {
    day, missing: plan.missing, config: plan.config,
    summary: summary ?? summarizeDay(plan, resultMap, skipped, false, now),
    trips,
  };
}
