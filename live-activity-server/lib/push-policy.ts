/**
 * Push frequency policy — only send APNs when ContentState meaningfully changes.
 * Priority 10 is reserved for high-signal transitions (Apple throttles Live Activity pushes).
 */

import type { ContentState, LiveActivitySession } from "./types.js";

export interface PushDecision {
  shouldPush: boolean;
  priority: 5 | 10;
  reason: string;
}

const MEANINGFUL_KEYS: Array<keyof ContentState> = [
  "statusLabel",
  "statusDetail",
  "departureDate",
  "arrivalDate",
  "fromPlatformText",
  "toPlatformText",
  "stopPlatforms",
  "isInMotion",
  "atStationCode",
  "atStationName",
  "prevStopCode",
  "nextStopCode",
  "lastPassedIndex",
  "trainDistanceToOriginKm",
];

export function diffContentState(previous: ContentState, next: ContentState): boolean {
  for (const key of MEANINGFUL_KEYS) {
    if (!valuesEqual(previous[key], next[key])) return true;
  }
  return false;
}

function valuesEqual(a: unknown, b: unknown): boolean {
  if (a === b) return true;
  if (typeof a === "number" && typeof b === "number") {
    if (Number.isNaN(a) && Number.isNaN(b)) return true;
    // Train distance: push when km changes by ~1 or crosses boarding threshold.
    return Math.abs(a - b) < 1;
  }
  return JSON.stringify(a) === JSON.stringify(b);
}

/** Signed delay in minutes from a "+5m" / "−2m" detail; null when the detail isn't a delay. */
function delayMinutes(detail: string | null): number | null {
  const match = detail?.trim().match(/^([+\-−])(\d+)m$/);
  if (!match) return null;
  return (match[1] === "+" ? 1 : -1) * Number(match[2]);
}

/** A one-minute delay drift is not worth spending the priority-10 budget on. */
function isMeaningfulDetailChange(previous: string | null, next: string | null): boolean {
  if (previous === next) return false;
  const before = delayMinutes(previous);
  const after = delayMinutes(next);
  if (before === null || after === null) return true;
  return Math.abs(after - before) >= 2;
}

export function decidePush(
  previous: ContentState | null,
  next: ContentState,
  nowMs = Date.now()
): PushDecision {
  if (!previous) {
    return { shouldPush: true, priority: 10, reason: "initial" };
  }

  if (!diffContentState(previous, next)) {
    return { shouldPush: false, priority: 5, reason: "no-op" };
  }

  // Close to boarding, every minute of departure shift matters; earlier, only 2+.
  const minutesToDeparture = (next.departureDate - swiftReferenceNow(nowMs)) / 60;
  const timeShiftThreshold = minutesToDeparture <= 10 ? 60 : 120;

  const highSignal =
    previous.statusLabel !== next.statusLabel ||
    isMeaningfulDetailChange(previous.statusDetail, next.statusDetail) ||
    previous.fromPlatformText !== next.fromPlatformText ||
    previous.toPlatformText !== next.toPlatformText ||
    previous.lastPassedIndex !== next.lastPassedIndex ||
    Math.abs(previous.arrivalDate - next.arrivalDate) >= timeShiftThreshold ||
    Math.abs(previous.departureDate - next.departureDate) >= timeShiftThreshold ||
    (previous.atStationCode !== next.atStationCode && next.atStationCode !== null);

  return {
    shouldPush: true,
    priority: highSignal ? 10 : 5,
    reason: highSignal ? "meaningful-change" : "minor-change",
  };
}

export function minPollIntervalMs(lastPushedAt: number | null): number {
  if (!lastPushedAt) return 0;
  const elapsed = Date.now() - lastPushedAt;
  // Floor just under the 15s tick so :00 / :15 / :30 / :45 pushes can all land.
  const floor = 12_000;
  return elapsed >= floor ? 0 : floor - elapsed;
}

/**
 * Closed-app keep-alive cadence. iOS can hold priority-5 Live Activity pushes on a locked
 * phone for 15+ minutes (trip 1638, Nov 15: seven accepted p5 keep-alives, none shown), so
 * keep-alives go out at priority 10 instead: every minute while it matters (boarding,
 * riding, arriving) and every 4 minutes earlier, to stay inside Apple's p10 budget.
 */
export const KEEP_ALIVE_ACTIVE_MS = 60_000;
export const KEEP_ALIVE_QUIET_MS = 240_000;

export interface KeepAlivePlan {
  intervalMs: number;
  /** Stale window that survives one late keep-alive at this cadence. */
  staleWindowSeconds: number;
}

export function keepAlivePlan(active: boolean): KeepAlivePlan {
  return active
    ? { intervalMs: KEEP_ALIVE_ACTIVE_MS, staleWindowSeconds: 120 }
    : { intervalMs: KEEP_ALIVE_QUIET_MS, staleWindowSeconds: 360 };
}

/** Swift JSONEncoder Date reference epoch — seconds between 1970-01-01 and 2001-01-01. */
const SWIFT_REFERENCE_EPOCH_OFFSET = 978_307_200;

/** Current time expressed in Swift reference seconds (matches payload date fields). */
export function swiftReferenceNow(nowMs = Date.now()): number {
  return nowMs / 1000 - SWIFT_REFERENCE_EPOCH_OFFSET;
}

/**
 * From departure to just past arrival the rider relies on Next stop, so every push goes
 * out at priority 10: iOS can hold priority-5 pushes for minutes (trip 3975, Oct 20).
 */
export function rideInProgress(
  state: Pick<ContentState, "departureDate" | "arrivalDate">,
  nowMs = Date.now()
): boolean {
  const now = swiftReferenceNow(nowMs);
  return now >= state.departureDate && now <= state.arrivalDate + 120;
}

/** GO publishes no live bus positions, so these trips run on timetable times only. */
export function isScheduledOnlyTrip(payload: Pick<LiveActivitySession["payload"], "mode" | "stopCodes">): boolean {
  return payload.mode === "bus" || (payload.stopCodes?.some(code => /^\d+$/.test(code)) ?? false);
}

/** Keep early saves registered, but do no live-trip polling until 30m before departure.
 * An earlier known departure wins; a later delay must not suspend an active trip.
 * Bus cards (app 1.1) print "Leaves in 1h 44 min" as fixed text that only redraws on a
 * push, so they poll from registration; their snapshot needs no network fetch.
 */
export function sessionPollingHasStarted(
  session: Pick<LiveActivitySession, "payload" | "lastContentState">,
  nowMs = Date.now()
): boolean {
  if (isScheduledOnlyTrip(session.payload)) return true;
  const departure = Math.min(session.payload.departureDate,
    session.lastContentState?.departureDate ?? session.payload.departureDate);
  return swiftReferenceNow(nowMs) >= departure - 30 * 60;
}

/**
 * Crucial trip windows deserve ~15s cadence (vs the ~60s Hobby default): the
 * boarding window around departure and the approach into the destination.
 *
 * - Boarding: [departure - 10m, departure + 2m]
 * - Arrival:  one stop before the destination, or arrivalDate within 6m
 */
export function sessionInCrucialWindow(
  session: {
    payload: { departureDate: number; arrivalDate: number; toCode: string };
    lastContentState: ContentState | null;
  },
  nowMs = Date.now()
): boolean {
  const now = swiftReferenceNow(nowMs);
  const { departureDate, arrivalDate, toCode } = session.payload;

  // Boarding window around scheduled departure.
  if (now >= departureDate - 600 && now <= departureDate + 120) {
    return true;
  }

  // Approaching destination by remaining time.
  const remaining = arrivalDate - now;
  if (remaining > -120 && remaining <= 360) {
    return true;
  }

  // Approaching destination by stop index (last passed is the stop before dest).
  const state = session.lastContentState;
  if (state && state.stopCodes.length >= 2) {
    const destIndex = state.stopCodes.indexOf(toCode);
    if (destIndex > 0 && state.lastPassedIndex === destIndex - 1 && remaining <= 720) {
      return true;
    }
  }

  return false;
}
