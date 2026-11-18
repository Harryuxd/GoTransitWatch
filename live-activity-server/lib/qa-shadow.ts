/**
 * Shadow-tracking QA: sample real trips each service day, run the server Live Activity
 * path on them without pushing, and grade what riders would have seen against what
 * GO's feeds later showed actually happened. Pure logic only; IO lives in qa-runner.ts.
 */

import { createHash } from "node:crypto";
import { dateFromTransitTime, stopCodesMatch } from "./go-transit.js";
import { decodeSwiftDate, torontoCivilToSwift, TRANSIT_TIME_ZONE } from "./swift-date.js";
import { canonicalPassengerCode } from "./trip-updater.js";
import type { TripReminderPayload } from "./types.js";

/**
 * Minutes after the service date's midnight (Toronto); past 24:00 for after-midnight trips.
 * A null start means first service. Windowed days are planned at 02:00 on the service date
 * so no trip is skipped as late, and stop at `end`: nothing new is shadowed, and the trips
 * that ran are graded and summarized.
 */
export interface QAWindow { start: number | null; end: number | null }

export interface QAConfig {
  trainTripsPerDirection: number;
  busRoutes: string[];
  busTripsPerRoute: number;
  maxActive: number;
  seed: string;
  window: QAWindow | null;
}

export const DEFAULT_QA_CONFIG: QAConfig = {
  trainTripsPerDirection: 2,
  busRoutes: ["16", "40", "47", "96"],
  busTripsPerRoute: 1,
  maxActive: 10,
  seed: "",
  window: null,
};

/** "09:30" → 570. Accepts up to 29:59 for after-midnight service; anything else is null. */
export function parseServiceMinutes(raw: string | undefined): number | null {
  const match = raw?.trim().match(/^(\d{1,2}):(\d{2})$/);
  if (!match) return null;
  const hour = Number(match[1]), minute = Number(match[2]);
  return hour < 30 && minute < 60 ? hour * 60 + minute : null;
}

export function qaConfigFromEnv(env: Record<string, string | undefined> = process.env): QAConfig {
  const int = (raw: string | undefined, fallback: number, max: number) => {
    const value = Number.parseInt(raw ?? "", 10);
    return Number.isFinite(value) && value >= 0 ? Math.min(value, max) : fallback;
  };
  const start = parseServiceMinutes(env.QA_WINDOW_START), end = parseServiceMinutes(env.QA_WINDOW_END);
  return {
    trainTripsPerDirection: int(env.QA_TRAIN_TRIPS_PER_DIRECTION, DEFAULT_QA_CONFIG.trainTripsPerDirection, 4),
    busRoutes: env.QA_BUS_ROUTES != null
      ? env.QA_BUS_ROUTES.split(",").map(r => r.trim()).filter(Boolean)
      : DEFAULT_QA_CONFIG.busRoutes,
    busTripsPerRoute: int(env.QA_BUS_TRIPS_PER_ROUTE, DEFAULT_QA_CONFIG.busTripsPerRoute, 3),
    maxActive: int(env.QA_MAX_ACTIVE, DEFAULT_QA_CONFIG.maxActive, 40) || 1,
    seed: env.QA_SEED?.trim() ?? "",
    window: start != null || end != null ? { start, end: end != null && (start == null || end > start) ? end : null } : null,
  };
}

/** Swift date of a service-day minute in Toronto, DST-safe. */
export function serviceMinuteToSwift(day: string, minutes: number): number {
  const [year, month, date] = day.split("-").map(Number);
  const civil = new Date(Date.UTC(year, month - 1, date, 0, minutes));
  return torontoCivilToSwift({
    year: civil.getUTCFullYear(), month: civil.getUTCMonth() + 1, day: civil.getUTCDate(),
    hour: civil.getUTCHours(), minute: civil.getUTCMinutes(), second: 0,
  });
}

/** Windowed days are planned from 02:00 on the service date, two hours before the 04:00 rollover. */
export const WINDOW_PLAN_MINUTE = 120;

export function windowEndSwift(plan: Pick<QAPlan, "day" | "config">): number | null {
  const end = plan.config.window?.end;
  return end == null ? null : serviceMinuteToSwift(plan.day, end);
}

const hhmm = (minutes: number) => `${String(Math.floor(minutes / 60)).padStart(2, "0")}:${String(minutes % 60).padStart(2, "0")}`;

export function windowLabel(window: QAWindow | null | undefined): string | null {
  if (!window) return null;
  return `${window.start == null ? "first service" : hhmm(window.start)}–${window.end == null ? "last service" : hhmm(window.end)}`;
}

export type QAMode = "train" | "bus";

export interface QATripPlan {
  id: string;
  mode: QAMode;
  lineCode: string;
  direction: string;
  tripNumber: string;
  bucket: Bucket;
  /** Every stop the trip serves, in order (passenger codes for trains). */
  stops: string[];
  boardIndex: number;
  payload: TripReminderPayload;
}

export interface QAPlan {
  version: 1;
  day: string;
  createdAt: string;
  config: QAConfig;
  /** Line variants whose timetable could not be fetched. */
  missing: string[];
  trips: QATripPlan[];
}

const BUCKETS = ["am-peak", "midday", "pm-peak", "evening"] as const;
/** "early" (before 06:00) only appears on windowed days, where buckets are labels rather than strata. */
type Bucket = typeof BUCKETS[number] | "early";
/** Minutes after the service date's midnight: am-peak from 06:00, midday 09:30, pm-peak 15:00, evening 19:00. */
function bucketOf(minutes: number): Bucket | null {
  if (minutes < 360) return null;
  if (minutes < 570) return "am-peak";
  if (minutes < 900) return "midday";
  if (minutes < 1140) return "pm-peak";
  return "evening";
}

function hashInt(...parts: string[]): number {
  return createHash("sha256").update(parts.join("|")).digest().readUInt32BE(0);
}

export interface LineVariant { lineCode: string; direction: string; mode: QAMode; name: string }

/** Train line-directions plus the configured bus routes that GO runs that day. */
export function qaLineVariants(allLines: unknown, busRoutes: string[]): LineVariant[] {
  const lines = (allLines as { AllLines?: { Line?: unknown } })?.AllLines?.Line;
  if (!Array.isArray(lines)) throw new Error("Malformed line list");
  const wanted = new Set(busRoutes.map(r => r.toUpperCase()));
  const variants = new Map<string, LineVariant>();
  for (const line of lines as Array<Record<string, unknown>>) {
    if (typeof line?.Code !== "string" || !Array.isArray(line.Variant)) continue;
    const mode: QAMode | null = line.IsTrain === true ? "train" : wanted.has(line.Code.toUpperCase()) ? "bus" : null;
    if (!mode) continue;
    for (const variant of line.Variant as Array<Record<string, unknown>>) {
      const direction = typeof variant?.Direction === "string" ? variant.Direction.trim() : "";
      if (!/^[NSEW]$/.test(direction)) continue;
      variants.set(`${line.Code}|${direction}`, { lineCode: line.Code, direction, mode, name: String(line.Name ?? line.Code) });
    }
  }
  return [...variants.values()].sort((a, b) => `${a.lineCode}|${a.direction}`.localeCompare(`${b.lineCode}|${b.direction}`));
}

interface ScheduledTrip { number: string; stops: Array<{ code: string; time: number }> }

function scheduledTrips(payload: unknown, mode: QAMode): ScheduledTrip[] {
  const lines = (payload as { Lines?: { Line?: unknown } })?.Lines?.Line;
  if (!Array.isArray(lines)) return [];
  const trips: ScheduledTrip[] = [];
  for (const line of lines as Array<Record<string, unknown>>) {
    for (const trip of Array.isArray(line?.Trip) ? line.Trip as Array<Record<string, unknown>> : []) {
      const number = String(trip?.Number ?? "").trim();
      if (!number || !Array.isArray(trip.Stops)) continue;
      const stops: ScheduledTrip["stops"] = [];
      for (const stop of trip.Stops as Array<Record<string, unknown>>) {
        const raw = String(stop?.Code ?? "").trim();
        const code = mode === "train" ? canonicalPassengerCode(raw) : raw;
        const time = dateFromTransitTime(typeof stop?.Time === "string" ? stop.Time : null, 0);
        if (!code || time == null || stops.some(s => s.code === code)) continue;
        stops.push({ code, time });
      }
      stops.sort((a, b) => a.time - b.time);
      if (stops.length >= 2) trips.push({ number, stops });
    }
  }
  return trips;
}

function serviceMinutesOf(swift: number, day: string): number {
  const midnight = Date.parse(`${day}T00:00:00Z`);
  const local = new Intl.DateTimeFormat("en-CA", {
    timeZone: TRANSIT_TIME_ZONE, year: "numeric", month: "2-digit", day: "2-digit", hour: "2-digit", minute: "2-digit", hourCycle: "h23",
  }).formatToParts(decodeSwiftDate(swift));
  const get = (type: string) => Number(local.find(p => p.type === type)?.value ?? 0);
  const civil = Date.UTC(get("year"), get("month") - 1, get("day"));
  return Math.round((civil - midnight) / 60_000) + get("hour") * 60 + get("minute");
}

/** Union when the trip leaves from it (platform cases), otherwise a third of the way in so the train approaches the boarding stop. */
function boardingIndex(trip: ScheduledTrip, mode: QAMode): number {
  if (mode === "bus") return 0;
  const union = trip.stops.findIndex(s => s.code === "UN");
  if (union >= 0 && union < trip.stops.length - 1) return union;
  return trip.stops.length >= 3 ? Math.max(1, Math.floor(trip.stops.length / 3)) : 0;
}

function tripPlan(day: string, variant: LineVariant, trip: ScheduledTrip, bucket: Bucket): QATripPlan {
  const boardIndex = boardingIndex(trip, variant.mode);
  const board = trip.stops[boardIndex];
  const dest = trip.stops[trip.stops.length - 1];
  return {
    id: `${variant.mode === "bus" ? "B" : "T"}${trip.number}`,
    mode: variant.mode,
    lineCode: variant.lineCode,
    direction: variant.direction,
    tripNumber: trip.number,
    bucket,
    stops: trip.stops.map(s => s.code),
    boardIndex,
    payload: {
      id: `qa-${day}-${trip.number}`,
      routeLabel: `${board.code} → ${dest.code}`,
      fromCode: board.code,
      toCode: dest.code,
      fromName: board.code,
      toName: dest.code,
      departureDate: board.time,
      arrivalDate: dest.time,
      lineName: variant.name,
      lineCode: variant.lineCode,
      tripNumber: trip.number,
      platformText: null,
      statusLabel: "On Time",
      statusDetail: null,
      mode: variant.mode,
      stopCodes: trip.stops.slice(boardIndex).map(s => s.code),
    },
  };
}

/**
 * Whether a trip's whole tracking window (30 min before boarding to 10 min after scheduled
 * arrival) fits the QA window and starts no earlier than `notBefore`.
 */
function fitsWindow(day: string, trip: ScheduledTrip, mode: QAMode, window: QAWindow, notBefore: number | null): boolean {
  const board = trip.stops[boardingIndex(trip, mode)].time, arrival = trip.stops[trip.stops.length - 1].time;
  if (notBefore != null && board - 30 * 60 < notBefore) return false;
  if (window.start != null && serviceMinutesOf(board, day) < window.start) return false;
  return window.end == null || arrival + 10 * 60 <= serviceMinuteToSwift(day, window.end);
}

/**
 * Deterministic per day + seed: every train line-direction gets trips spread across
 * peak/midday/evening buckets (rotating by day), plus trips on the configured bus routes.
 * With a window, each line-direction's eligible trips are split into equal slices by
 * departure instead, one pick per slice.
 */
export function sampleTrips(
  day: string,
  variants: Array<{ variant: LineVariant; schedule: unknown }>,
  config: QAConfig,
  notBefore: number | null = null
): QATripPlan[] {
  const picked: QATripPlan[] = [];
  const seen = new Set<string>();
  const window = config.window ?? null;
  variants.forEach(({ variant, schedule }, index) => {
    const key = `${variant.lineCode}|${variant.direction}`;
    const count = variant.mode === "train" ? config.trainTripsPerDirection : config.busTripsPerRoute;
    if (window) {
      const eligible = scheduledTrips(schedule, variant.mode)
        .filter(trip => !seen.has(trip.number) && fitsWindow(day, trip, variant.mode, window, notBefore))
        .sort((a, b) => a.stops[0].time - b.stops[0].time);
      const slices = Math.min(count, eligible.length);
      for (let n = 0; n < slices; n++) {
        const pool = eligible.slice(Math.floor(n * eligible.length / slices), Math.floor((n + 1) * eligible.length / slices))
          .filter(t => !seen.has(t.number));
        if (!pool.length) continue;
        const trip = pool[hashInt(config.seed, day, key, "window", String(n)) % pool.length];
        seen.add(trip.number);
        picked.push(tripPlan(day, variant, trip, bucketOf(serviceMinutesOf(trip.stops[0].time, day)) ?? "early"));
      }
      return;
    }
    const byBucket = new Map<Bucket, ScheduledTrip[]>();
    for (const trip of scheduledTrips(schedule, variant.mode)) {
      if (seen.has(trip.number)) continue;
      const bucket = bucketOf(serviceMinutesOf(trip.stops[0].time, day));
      if (bucket) byBucket.set(bucket, [...(byBucket.get(bucket) ?? []), trip]);
    }
    const start = (hashInt(config.seed, day, key) + index) % BUCKETS.length;
    const order: Bucket[] = BUCKETS.map((_, offset) => BUCKETS[(start + offset) % BUCKETS.length]).filter(b => byBucket.has(b));
    for (let n = 0; n < count && order.length; n++) {
      const bucket = order[n % order.length];
      const pool = (byBucket.get(bucket) ?? []).filter(t => !seen.has(t.number));
      if (!pool.length) continue;
      const trip = pool[hashInt(config.seed, day, key, bucket, String(n)) % pool.length];
      seen.add(trip.number);
      picked.push(tripPlan(day, variant, trip, bucket));
    }
  });
  return picked.sort((a, b) => a.payload.departureDate - b.payload.departureDate);
}

/** Tracking starts 30 min before departure and runs until the (possibly delayed) arrival plus grace. */
export function trackingWindow(trip: QATripPlan, latestArrival: number | null): { start: number; end: number } {
  const arrival = Math.min(Math.max(trip.payload.arrivalDate, latestArrival ?? 0), trip.payload.arrivalDate + 2 * 3600);
  return { start: trip.payload.departureDate - 30 * 60, end: arrival + 10 * 60 };
}

export interface QAGlance { at: string | null; prev: string | null; next: string | null; moving: boolean | null; delay: number | null }

export type QAAlertKind = "platform" | "delay" | "cancelled" | "boarding" | "approaching" | "stop" | "arrived" | "unverified" | "service-alert" | "other";
/** A notification the server would have sent on a tick, classified from its text. */
export interface QAAlert { kind: QAAlertKind; title: string; body: string; quiet: boolean; platform: string | null; delay: number | null }

/** Reads what an `attentionUpdate` alert says; the decision itself stays in attention-policy.ts. */
export function classifyAlert(alert: { title: string; body: string; quiet?: boolean }, payload: Pick<TripReminderPayload, "toName">): QAAlert {
  const title = alert.title;
  const platform = title.match(/^(?:Platform|Gate) Changed:\s*(.+)$/)?.[1]?.trim() ?? null;
  const delayMatch = title.match(/^Delayed (\d+)\s*m/);
  const kind: QAAlertKind = platform != null ? "platform"
    : delayMatch ? "delay"
    : title === "Trip cancelled" ? "cancelled"
    : /^(Train|Bus) (Arrived|Boarding) at /.test(title) ? "boarding"
    : title === `Approaching ${payload.toName}` ? "approaching"
    : title.startsWith("Approaching ") ? "stop"
    : title.startsWith("Welcome to ") ? "arrived"
    : title.startsWith("Can't confirm") ? "unverified"
    : "other";
  return { kind, title, body: alert.body, quiet: alert.quiet === true, platform, delay: delayMatch ? Number(delayMatch[1]) : null };
}

/** One cron tick: what the Live Activity would show, and what GO's feeds said at that moment. All dates Swift seconds. */
export interface QATick {
  t: number;
  status: string;
  detail: string | null;
  dep: number;
  arr: number;
  platform: string | null;
  confirmed: boolean | null;
  last: number;
  nextStop: string | null;
  phase: "pre" | "onboard" | "arrived";
  /** The real poll would have sent this state to APNs. */
  push: boolean;
  /** The real poll would have ended the Live Activity on this tick. */
  ended: boolean;
  live: boolean;
  stopTimes: boolean;
  glance: QAGlance | null;
  ns: { sched: number | null; computed: number | null; status: string | null; platform: string | null; actual: string | null } | null;
  union: string | null;
  sched: { dep: number | null; depComputed: number | null; arr: number | null; arrComputed: number | null; track: string | null; trackActual: boolean } | null;
  /** Notifications that would have gone out this tick. Absent on ticks recorded before alert shadowing. */
  alerts?: QAAlert[];
}

export type Severity = "fail" | "warn" | "info";
export interface QAFinding { rule: string; severity: Severity; at: number | null; message: string }
export type Verdict = "pass" | "warn" | "fail" | "inconclusive";

export interface QATripResult {
  id: string;
  verdict: Verdict;
  findings: QAFinding[];
  stats: {
    ticks: number;
    pushes: number;
    glanceTicks: number;
    firstDepartedShownAt: number | null;
    trainLeftAt: number | null;
    actualArrivalAt: number | null;
    arrivalDelayMinutes: number | null;
    platformShown: string | null;
    platformTruth: string | null;
    /** Would-be notifications by kind; null when no tick carried alert data. */
    alerts?: Partial<Record<QAAlertKind, number>> | null;
  };
  evaluatedAt: string;
}

export function clock(swift: number | null): string {
  if (swift == null) return "—";
  return new Intl.DateTimeFormat("en-CA", { timeZone: TRANSIT_TIME_ZONE, hour: "2-digit", minute: "2-digit", hourCycle: "h23" })
    .format(decodeSwiftDate(swift));
}

/** Platform numbers in any of our labels ("Platform 5 & 6", "P5 | P6", "Platform 5 · was 4"). */
export function platformTokens(raw: string | null | undefined): string[] {
  if (!raw) return [];
  return [...new Set(raw.split("·")[0]
    .replace(/scheduled|predicted|platform|plat/gi, " ")
    .split(/&|\/|,|\||\band\b/i)
    .map(part => part.trim().toUpperCase().replace(/[^0-9A-Z]/g, "").replace(/^P(?=\d)/, ""))
    .filter(token => /\d/.test(token)))].sort();
}

/**
 * Train position along the trip's full stop list: whole = at a stop, .5 = just past one.
 * Glance Next alone is not evidence; it often names a stop several ahead (MI 2749: Next=ME leaving Union).
 */
export function glancePosition(stops: string[], glance: QAGlance | null): number | null {
  if (!glance) return null;
  const index = (raw: string | null) => {
    const code = raw ? canonicalPassengerCode(raw) : "";
    return code ? stops.findIndex(s => s === code) : -1;
  };
  const at = index(glance.at), prev = index(glance.prev), next = index(glance.next);
  if (at >= 0) return at;
  if (prev >= 0) return prev + 0.5;
  // GO placed the train at a track point (2726, Nov 17: at H403, next ER): it is just
  // short of Next. Without a current point, an unknown Prev → Next stays unplaced.
  if (glance.at && next > 0) return next - 0.5;
  return null;
}

/**
 * Trains don't reverse. GO's Milton glance keeps Prev=ME for the whole run between stops
 * (Nov 13: 2712/2724 "between ME and SR" at Kipling), so a Prev-only position behind a
 * stop GO already placed the train at is dropped.
 */
export function monotonicPositions(positions: Array<number | null>): Array<number | null> {
  let furthestAt = -Infinity;
  return positions.map(p => {
    if (p == null) return null;
    if (Number.isInteger(p)) {
      furthestAt = Math.max(furthestAt, p);
      return p;
    }
    return p < furthestAt ? null : p;
  });
}

/**
 * GO's glance sometimes freezes: the exact same moving position and delay, minute after
 * minute (3012, Nov 16: "MD→BL, 36s late" 09:54–09:57, then past Bloor at 09:58). A repeat
 * of a *moving* glance is stale, not evidence of where the train is.
 */
export function frozenGlance(previous: QATick | undefined, current: QATick): boolean {
  const a = previous?.glance, b = current.glance;
  if (!a || !b || b.moving !== true) return false;
  return a.at === b.at && a.prev === b.prev && a.next === b.next && a.moving === b.moving && a.delay === b.delay;
}

const departedShown = (tick: QATick) => tick.phase !== "pre" || tick.status.toLowerCase() === "departed";
const minutes = (seconds: number) => Math.round(seconds / 60);

export function evaluateTrip(trip: QATripPlan, ticks: QATick[], now = new Date()): QATripResult {
  const findings: QAFinding[] = [];
  const add = (rule: string, severity: Severity, at: number | null, message: string) => findings.push({ rule, severity, at, message });
  const sorted = [...ticks].sort((a, b) => a.t - b.t);
  const shown = sorted.filter(t => !t.ended);
  const board = trip.boardIndex, dest = trip.stops.length - 1;
  const boardCode = trip.stops[board], destCode = trip.stops[dest];
  const pos = monotonicPositions(sorted.map(t => glancePosition(trip.stops, t.glance)));
  const posAt = new Map(sorted.map((t, i) => [t, pos[i]]));
  const stillAtOrBefore = (t: QATick) => {
    const p = posAt.get(t);
    return p != null && (p < board || (p === board && t.glance?.moving !== true));
  };

  const leftTick = sorted.find((t, i) => pos[i] != null && pos[i]! > board);
  const trainLeftAt = leftTick?.t ?? null;
  const arrivedTick = sorted.find((t, i) => pos[i] != null && pos[i]! >= dest && t.glance?.moving !== true);
  const lastSched = [...sorted].reverse().find(t => t.sched?.arrComputed != null || t.sched?.arr != null)?.sched;
  const actualArrivalAt = arrivedTick?.t ?? lastSched?.arrComputed ?? null;
  const arrivalDelay = actualArrivalAt != null ? actualArrivalAt - trip.payload.arrivalDate : null;
  const firstDeparted = shown.find(departedShown) ?? null;

  if (trip.mode === "train") {
    // 3760: "Departed" while GO still placed the train at or short of the boarding stop.
    if (firstDeparted) {
      const contradiction = shown.find(t => t.t >= firstDeparted.t && (trainLeftAt == null || t.t < trainLeftAt) && stillAtOrBefore(t));
      if (contradiction) {
        const early = (trainLeftAt ?? contradiction.t) - firstDeparted.t;
        const p = posAt.get(contradiction)!;
        add("departed-early", early >= 60 || contradiction === firstDeparted ? "fail" : "warn", firstDeparted.t,
          `Showed departed at ${clock(firstDeparted.t)} but GO had the train ${p === board ? `at ${boardCode}` : `short of ${boardCode}`} at ${clock(contradiction.t)}` +
          (trainLeftAt != null ? `; it left about ${clock(trainLeftAt)} (${minutes(early)} min later)` : ""));
      }
    }

    // A late train still short of the boarding stop needs a later departure time, not a frozen "now".
    const stuck = shown.filter(t => t.phase === "pre" && t.t > t.dep + 120 && stillAtOrBefore(t));
    if (stuck.length) {
      const worst = stuck[stuck.length - 1];
      const late = worst.t - worst.dep;
      add("departure-time-passed", late >= 300 ? "fail" : "warn", stuck[0].t,
        `Departure still showed ${clock(worst.dep)} at ${clock(worst.t)} while the train had not left ${boardCode} (${minutes(late)} min past)`);
    }

    // 3625: Next stop ran ahead of where GO placed the train.
    let episode: { start: QATick; ticks: number; maxAhead: number; next: string; trainAt: string } | null = null;
    const flush = () => {
      if (!episode) return;
      add("next-stop-ahead", episode.ticks >= 2 || episode.maxAhead >= 2 ? "fail" : "warn", episode.start.t,
        `Next stop showed ${episode.next} while the train was ${episode.trainAt} at ${clock(episode.start.t)} ` +
        `(${episode.maxAhead} stop${episode.maxAhead === 1 ? "" : "s"} ahead, ${episode.ticks} tick${episode.ticks === 1 ? "" : "s"})`);
      episode = null;
    };
    for (const t of shown) {
      const previousTick = sorted[sorted.indexOf(t) - 1];
      const p = frozenGlance(previousTick, t) ? null : posAt.get(t);
      const nextIndex = t.nextStop ? trip.stops.indexOf(canonicalPassengerCode(t.nextStop)) : -1;
      if (t.phase !== "onboard" || p == null || nextIndex < 0) { flush(); continue; }
      const allowed = Number.isInteger(p) && t.glance?.moving === false ? p : Math.floor(p) + 1;
      const ahead = nextIndex - allowed;
      if (ahead <= 0) { flush(); continue; }
      const trainAt = Number.isInteger(p) ? `at ${trip.stops[p]}` : `between ${trip.stops[Math.floor(p)]} and ${trip.stops[Math.ceil(p)]}`;
      if (episode) { episode.ticks += 1; episode.maxAhead = Math.max(episode.maxAhead, ahead); }
      else episode = { start: t, ticks: 1, maxAhead: ahead, next: t.nextStop!, trainAt };
    }
    flush();

    const behindPrediction = shown.filter(t => t.phase === "pre" && t.ns?.computed != null && t.ns.computed - t.dep >= 120);
    if (behindPrediction.length) {
      const worst = behindPrediction.reduce((a, b) => (b.ns!.computed! - b.dep > a.ns!.computed! - a.dep ? b : a));
      const gap = worst.ns!.computed! - worst.dep;
      add("departure-prediction", gap >= 300 ? "fail" : "warn", behindPrediction[0].t,
        `GO NextService predicted departure ${clock(worst.ns!.computed)} at ${clock(worst.t)} but the card showed ${clock(worst.dep)} (${minutes(gap)} min earlier, ${behindPrediction.length} tick(s))`);
    }

    const unavailable = shown.filter(t => t.status === "Live tracking unavailable" && t.glance);
    if (unavailable.length) {
      add("tracking-unavailable", "fail", unavailable[0].t,
        `Showed "Live tracking unavailable" on ${unavailable.length} tick(s) while GO's glance feed had the train`);
    }

    // The Live Activity ends at arrival + 2 min; it must not vanish while the train is still en route.
    const endTick = sorted.find(t => t.ended);
    if (endTick && arrivedTick && endTick.t < arrivedTick.t) {
      const p = posAt.get(endTick);
      if (p != null && p < dest) {
        add("ended-before-arrival", "fail", endTick.t,
          `Live Activity would end at ${clock(endTick.t)} while the train was ${Math.ceil(dest - p)} stop(s) from ${destCode}; it arrived ${clock(arrivedTick.t)}`);
      }
    }
  }

  // Union "5 & 6": the platform on the card at departure must match GO's final confirmed one.
  const beforeLeave = shown.filter(t => t.phase === "pre" && (trainLeftAt == null || t.t < trainLeftAt));
  const truthTick = [...beforeLeave].reverse().find(t => t.union) ??
    [...beforeLeave].reverse().find(t => t.ns?.actual) ??
    [...beforeLeave].reverse().find(t => t.sched?.trackActual && t.sched.track);
  const platformTruth = truthTick ? truthTick.union ?? truthTick.ns?.actual ?? truthTick.sched?.track ?? null : null;
  const platformShown = beforeLeave.at(-1)?.platform ?? null;
  if (trip.mode === "train") {
    if (!platformTruth) {
      add("platform", "info", null, "GO never confirmed a boarding platform while tracked");
    } else {
      const truth = platformTokens(platformTruth), seen = platformTokens(platformShown);
      if (truth.join("&") !== seen.join("&")) {
        const collapsed = truth.length >= 2 && seen.length === 1 && truth.includes(seen[0]);
        add("platform", "fail", beforeLeave.at(-1)?.t ?? null, collapsed
          ? `Shared platform collapsed: card showed "${platformShown}" but GO posted "${platformTruth}"`
          : `Card showed "${platformShown ?? "no platform"}" at departure but GO confirmed "${platformTruth}"`);
      }
    }
  }

  if (actualArrivalAt != null && arrivalDelay != null) {
    const tenOut = [...shown].reverse().find(t => t.t <= actualArrivalAt - 600 && t.t >= trip.payload.departureDate - 1800);
    if (tenOut) {
      const error = tenOut.arr - actualArrivalAt;
      if (Math.abs(error) > 180) {
        add("arrival-eta", Math.abs(error) > 300 ? "fail" : "warn", tenOut.t,
          `At ${clock(tenOut.t)} the card said arrive ${clock(tenOut.arr)}; it arrived ${clock(actualArrivalAt)} (${error > 0 ? "+" : ""}${minutes(error)} min off)`);
      }
    }
    const beforeArrival = shown.filter(t => t.t < actualArrivalAt);
    if (arrivalDelay >= 300 && beforeArrival.length && !beforeArrival.some(t => t.status === "Delayed")) {
      add("delay-label", "fail", actualArrivalAt, `Arrived ${minutes(arrivalDelay)} min late but the card never showed Delayed`);
    }
    const lastOnboard = [...beforeArrival].reverse().find(t => t.phase === "onboard");
    const shownDelay = Number(lastOnboard?.detail?.match(/^\+(\d+)m$/)?.[1] ?? 0);
    if (arrivalDelay < 120 && lastOnboard?.status === "Delayed" && shownDelay >= 5) {
      add("delay-label", "warn", lastOnboard.t, `Card still showed Delayed ${lastOnboard.detail} near arrival but the train was on time`);
    }
  }

  // 15570: bus cards print fixed "Leaves in …" text that only redraws when a push lands.
  const threshold = trip.mode === "bus" ? 180 : 300;
  const live = shown.filter(t => t.t <= (actualArrivalAt ?? t.arr));
  let lastPush: QATick | null = null, silent = 0, reported = false;
  for (const t of live) {
    if (t.push) { lastPush = t; silent = 0; continue; }
    silent += 1;
    if (!reported && lastPush && silent >= 2 && t.t - lastPush.t > threshold) {
      reported = true;
      add("stale-updates", trip.mode === "bus" ? "fail" : "warn", lastPush.t,
        `No Live Activity push from ${clock(lastPush.t)} to at least ${clock(t.t)} (${minutes(t.t - lastPush.t)} min)` +
        (trip.mode === "bus" ? "; the bus countdown text would freeze" : ""));
    }
  }
  const gaps = sorted.slice(1).filter((t, i) => t.t - sorted[i].t > 180);
  if (gaps.length) add("harness-gap", "info", gaps[0].t, `${gaps.length} gap(s) over 3 min between QA ticks (cron or time budget), not a rider-facing issue`);

  if (trip.mode === "bus") {
    const lagging = shown.filter(t => t.phase === "pre" && t.ns?.computed != null && t.ns.computed - t.dep >= 180);
    if (lagging.length) {
      const worst = lagging.reduce((a, b) => (b.ns!.computed! - b.dep > a.ns!.computed! - a.dep ? b : a));
      add("bus-times-stale", "warn", lagging[0].t,
        `GO predicted the bus at ${clock(worst.ns!.computed)} but the card kept ${clock(worst.dep)} (${minutes(worst.ns!.computed! - worst.dep)} min late, ${lagging.length} tick(s))`);
    }
  }

  const alertCounts = gradeNotifications(trip, sorted, add, { posAt, trainLeftAt, actualArrivalAt, platformTruth });

  const glanceTicks = sorted.filter(t => t.glance).length;
  let verdict: Verdict = findings.some(f => f.severity === "fail") ? "fail" : findings.some(f => f.severity === "warn") ? "warn" : "pass";
  if (verdict === "pass" && (!sorted.length || (trip.mode === "train" && glanceTicks === 0))) {
    verdict = "inconclusive";
    add("coverage", "info", null, sorted.length ? "GO's glance feed never showed this train; position rules were skipped" : "Never tracked");
  }
  return {
    id: trip.id,
    verdict,
    findings,
    stats: {
      ticks: sorted.length,
      pushes: sorted.filter(t => t.push).length,
      glanceTicks,
      firstDepartedShownAt: firstDeparted?.t ?? null,
      trainLeftAt,
      actualArrivalAt,
      arrivalDelayMinutes: arrivalDelay == null ? null : minutes(arrivalDelay),
      platformShown,
      platformTruth,
      alerts: alertCounts,
    },
    evaluatedAt: now.toISOString(),
  };
}

/** A Live Activity delay this large must have produced a delay notification. */
const ALERT_DELAY_MINUTES = 5;

/**
 * Compares would-be notifications with the Live Activity on the same tick and with the outcome.
 * Only ticks that carry `alerts` count, so trips recorded before alert shadowing grade as before.
 */
function gradeNotifications(
  trip: QATripPlan,
  sorted: QATick[],
  add: (rule: string, severity: Severity, at: number | null, message: string) => void,
  ctx: { posAt: Map<QATick, number | null>; trainLeftAt: number | null; actualArrivalAt: number | null; platformTruth: string | null }
): Partial<Record<QAAlertKind, number>> | null {
  const covered = sorted.filter(t => Array.isArray(t.alerts));
  if (!covered.length) return null;
  const sent = covered.flatMap(t => t.alerts!.map(alert => ({ t, alert })));
  const counts: Partial<Record<QAAlertKind, number>> = {};
  for (const { alert } of sent) counts[alert.kind] = (counts[alert.kind] ?? 0) + 1;
  const tripAlerts = sent.filter(s => s.alert.kind !== "service-alert");
  const shown = covered.filter(t => !t.ended);
  const same = (a: string | null, b: string | null) => platformTokens(a).join("&") === platformTokens(b).join("&");
  const delayOf = (t: QATick) => /delay|late/i.test(t.status)
    ? Number(t.detail?.match(/^\+(\d+)/)?.[1] ?? Math.max(0, Math.floor((t.arr - trip.payload.arrivalDate) / 60)))
    : 0;
  const lag = (rule: string, what: string, changedAt: number, alertAt: number, warnAfter: number, failAfter: number) => {
    const late = alertAt - changedAt;
    if (late > warnAfter) {
      add(rule, late > failAfter ? "fail" : "warn", alertAt,
        `${what} alert at ${clock(alertAt)}, ${minutes(late)} min after the Live Activity changed at ${clock(changedAt)}`);
    }
  };

  // Platform: the alert must name the platform the card shows, and GO's final one.
  for (const { t, alert } of tripAlerts.filter(s => s.alert.kind === "platform")) {
    if (!same(alert.platform, t.platform)) {
      add("alert-platform-mismatch", "fail", t.t, `Alert said "${alert.platform}" at ${clock(t.t)} but the Live Activity showed "${t.platform ?? "no platform"}"`);
    }
  }
  const platformAlerts = tripAlerts.filter(s => s.alert.kind === "platform" && (ctx.trainLeftAt == null || s.t.t < ctx.trainLeftAt));
  const lastPlatformAlert = platformAlerts.at(-1);
  if (lastPlatformAlert && ctx.platformTruth && !same(lastPlatformAlert.alert.platform, ctx.platformTruth)) {
    add("alert-platform-wrong", "fail", lastPlatformAlert.t.t,
      `Last platform alert said "${lastPlatformAlert.alert.platform}" but GO confirmed "${ctx.platformTruth}"`);
  }
  const departed = (t: QATick) => t.phase !== "pre" || (ctx.trainLeftAt != null && t.t >= ctx.trainLeftAt);
  const preDeparture = shown.filter(t => !departed(t));
  for (let i = 1; i < preDeparture.length; i++) {
    const before = preDeparture[i - 1], after = preDeparture[i];
    if (!platformTokens(before.platform).length || !platformTokens(after.platform).length || same(before.platform, after.platform)) continue;
    const alert = platformAlerts.find(s => s.t.t >= after.t && same(s.alert.platform, after.platform));
    const changedAgain = preDeparture.slice(i + 1).find(t => !same(t.platform, after.platform));
    if (!alert || (changedAgain && alert.t.t > changedAgain.t)) {
      add("missing-platform-alert", "fail", after.t, `Live Activity changed platform "${before.platform}" → "${after.platform}" at ${clock(after.t)} with no platform alert`);
    } else {
      lag("alert-late", "Platform", after.t, alert.t.t, 120, 300);
    }
  }
  for (const { t, alert } of platformAlerts) {
    const prior = [...preDeparture].reverse().find(p => p.t < t.t);
    if (prior && same(prior.platform, alert.platform)) {
      add("alert-platform-noop", "warn", t.t, `"${alert.title}" at ${clock(t.t)} but the platform was already ${prior.platform}`);
    }
  }

  // Delay: an alert must match a Delayed card, and a real delay must produce one.
  const delayAlerts = tripAlerts.filter(s => s.alert.kind === "delay");
  for (const { t, alert } of delayAlerts) {
    const shownDelay = delayOf(t);
    if (!shownDelay || Math.abs(shownDelay - (alert.delay ?? 0)) >= 3) {
      add("alert-delay-mismatch", "fail", t.t, `"${alert.title}" at ${clock(t.t)} while the Live Activity showed ${t.status}${t.detail ? ` ${t.detail}` : ""}`);
    }
  }
  const beforeArrival = shown.filter(t => ctx.actualArrivalAt == null || t.t < ctx.actualArrivalAt);
  const firstDelayed = beforeArrival.find(t => delayOf(t) >= ALERT_DELAY_MINUTES);
  if (firstDelayed && !delayAlerts.some(s => s.t.t <= firstDelayed.t)) {
    const alert = delayAlerts.find(s => s.t.t >= firstDelayed.t);
    if (!alert) {
      add("missing-delay-alert", "fail", firstDelayed.t, `Live Activity showed ${firstDelayed.status} ${firstDelayed.detail ?? ""} from ${clock(firstDelayed.t)} but no delay alert went out`.replace("  ", " "));
    } else {
      lag("alert-late", "Delay", firstDelayed.t, alert.t.t, 180, 600);
    }
  }

  // Cancelled: the "Trip cancelled" alert must follow the card (and only a cancelled card).
  // A "Can't confirm" warning already sent stands in for it, since the policy never sends both.
  const cancelled = shown.find(t => /cancel/i.test(t.status));
  const cancelAlerts = tripAlerts.filter(s => s.alert.kind === "cancelled");
  for (const { t, alert } of cancelAlerts) {
    if (!/cancel/i.test(t.status)) add("alert-cancel-mismatch", "fail", t.t, `"${alert.title}" at ${clock(t.t)} while the Live Activity showed ${t.status}`);
  }
  if (cancelled) {
    const departs = trip.payload.departureDate;
    const h24 = clock(departs), h12 = h24.replace(/^0?(\d+):/, (_, h) => `${Number(h) % 12 || 12}:`);
    const warned = tripAlerts.find(s => s.alert.kind === "unverified" && s.t.t <= cancelled.t);
    const serviceNotice = sent.find(({ alert }) => alert.kind === "service-alert" && /cancel/i.test(`${alert.title} ${alert.body}`)
      && (alert.body.includes(h24) || alert.body.includes(h12) || alert.title.includes(h12)));
    const told = cancelAlerts.find(s => s.t.t >= cancelled.t) ?? warned ?? serviceNotice;
    if (!told) {
      add("missing-cancel-alert", "fail", cancelled.t, `Live Activity showed Cancelled at ${clock(cancelled.t)} but no notification said so`);
    } else if (told.alert.kind === "cancelled") {
      lag("alert-late", "Cancellation", cancelled.t, told.t.t, 120, 300);
    }
  }

  // Repeats: the same alert twice, or platform/delay alerts swinging back and forth.
  const titles = new Map<string, number>();
  for (const { t, alert } of tripAlerts) {
    if (titles.has(alert.title)) add("duplicate-alert", "warn", t.t, `"${alert.title}" sent at ${clock(titles.get(alert.title)!)} and again at ${clock(t.t)}`);
    else titles.set(alert.title, t.t);
  }
  const platformSeq = platformAlerts.map(s => platformTokens(s.alert.platform).join("&"));
  if (platformSeq.some((p, i) => i >= 2 && p === platformSeq[i - 2] && p !== platformSeq[i - 1])) {
    add("alert-flip-flop", "warn", platformAlerts[0].t.t, `Platform alerts swung back and forth: ${platformAlerts.map(s => s.alert.platform).join(" → ")}`);
  }
  const delays = delayAlerts.map(s => s.alert.delay ?? 0);
  const turns = delays.slice(2).filter((d, i) => Math.sign(d - delays[i + 1]) !== 0 && Math.sign(d - delays[i + 1]) !== Math.sign(delays[i + 1] - delays[i])).length;
  if (turns >= 1) add("alert-flip-flop", "warn", delayAlerts[0].t.t, `Delay alerts went up and down: ${delays.map(d => `${d}m`).join(" → ")}`);

  // Arrival: nothing after "Welcome", and "Welcome" only once the train is actually there.
  const welcome = tripAlerts.find(s => s.alert.kind === "arrived");
  if (welcome && trip.mode === "train") {
    const p = ctx.posAt.get(welcome.t);
    const dest = trip.stops.length - 1;
    if (p != null && p < dest - 0.5) {
      add("alert-arrived-early", "fail", welcome.t.t, `"${welcome.alert.title}" at ${clock(welcome.t.t)} while GO had the train ${Math.ceil(dest - p)} stop(s) from ${trip.stops[dest]}`);
    }
  }
  const cutoff = welcome?.t.t ?? (ctx.actualArrivalAt != null ? ctx.actualArrivalAt + 120 : null);
  const after = cutoff == null ? [] : tripAlerts.filter(s => s.t.t > cutoff && s !== welcome);
  if (after.length) {
    add("alert-after-arrival", "fail", after[0].t.t, `${after.length} alert(s) after arrival, first "${after[0].alert.title}" at ${clock(after[0].t.t)}`);
  }
  return counts;
}

export interface QADaySummary {
  day: string;
  final: boolean;
  generatedAt: string;
  window: string | null;
  planned: number;
  evaluated: number;
  skipped: number;
  verdicts: Record<Verdict, number>;
  rules: Record<string, { fail: number; warn: number }>;
  failing: Array<{ id: string; line: string; tripNumber: string; route: string; rules: string[] }>;
  /** Would-be notifications across trips that had alert data. Absent on summaries saved before alert shadowing. */
  alerts?: { trips: number; total: number; byKind: Partial<Record<QAAlertKind, number>> };
}

export function summarizeDay(plan: QAPlan, results: Record<string, QATripResult>, skipped: Set<string>, final: boolean, now = new Date()): QADaySummary {
  const verdicts: Record<Verdict, number> = { pass: 0, warn: 0, fail: 0, inconclusive: 0 };
  const rules: QADaySummary["rules"] = {};
  const failing: QADaySummary["failing"] = [];
  for (const trip of plan.trips) {
    const result = results[trip.id];
    if (!result) continue;
    verdicts[result.verdict] += 1;
    for (const finding of result.findings) {
      if (finding.severity === "info") continue;
      (rules[finding.rule] ??= { fail: 0, warn: 0 })[finding.severity] += 1;
    }
    if (result.verdict === "fail") {
      failing.push({
        id: trip.id, line: `${trip.lineCode} ${trip.direction}`, tripNumber: trip.tripNumber, route: trip.payload.routeLabel,
        rules: [...new Set(result.findings.filter(f => f.severity === "fail").map(f => f.rule))],
      });
    }
  }
  const alerts: QADaySummary["alerts"] = { trips: 0, total: 0, byKind: {} };
  for (const trip of plan.trips) {
    const counts = results[trip.id]?.stats.alerts;
    if (!counts) continue;
    alerts.trips += 1;
    for (const [kind, n] of Object.entries(counts) as Array<[QAAlertKind, number]>) {
      alerts.total += n;
      alerts.byKind[kind] = (alerts.byKind[kind] ?? 0) + n;
    }
  }
  return {
    day: plan.day, final, generatedAt: now.toISOString(), window: windowLabel(plan.config.window), planned: plan.trips.length,
    evaluated: Object.keys(results).length, skipped: skipped.size, verdicts, rules, failing, alerts,
  };
}

export function discordSummary(summary: QADaySummary): string {
  const v = summary.verdicts;
  const a = summary.alerts;
  const lines = [
    `**Shadow QA ${summary.day}${summary.window ? ` (${summary.window})` : ""}** — ${v.pass} pass · ${v.warn} warn · ${v.fail} fail · ${v.inconclusive} inconclusive (${summary.planned} planned, ${summary.skipped} skipped)`,
    ...(a?.trips ? [`Notifications on ${a.trips} trip(s): ${a.total} would have sent${a.total ? ` (${Object.entries(a.byKind).map(([k, n]) => `${k} ${n}`).join(", ")})` : ""}`] : []),
    ...Object.entries(summary.rules).map(([rule, c]) => `• ${rule}: ${c.fail} fail, ${c.warn} warn`),
    ...summary.failing.slice(0, 15).map(f => `✗ ${f.line} #${f.tripNumber} ${f.route}: ${f.rules.join(", ")}`),
  ];
  return lines.join("\n").slice(0, 1900);
}

export function isUnionBoarding(trip: QATripPlan): boolean {
  return stopCodesMatch(trip.payload.fromCode, "UN");
}
