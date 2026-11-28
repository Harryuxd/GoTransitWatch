/**
 * Ports LiveActivityTripUpdater.refresh + LiveActivityContentStateBuilder for server-side pushes.
 *
 * ETA rule (mirrors iOS): DelaySeconds / NextService computed times are always
 * applied to *timetable* corridor times from Schedule/Trip (fallback: payload).
 * Never add delay onto already-live departure/arrival values.
 */

import {
  dateFromTransitTime,
  extractActiveTrains,
  extractNextServiceTrips,
  fetchActiveTrains,
  fetchNextService,
  fetchTripScheduleForServiceDay,
  fetchUnionDepartures,
  unionBoardPlatforms,
  fetchUPTripUpdates,
  fetchUPVehiclePositions,
  findTripStopDictionaries,
  matchActiveTrain,
  type ActiveTrainRecord,
  platformLabel,
  preferredPlatformText,
  resolvedPlatformFromTrip,
  snapToTripDay,
  trackPlatformIsActual,
  tripPlatformIsActual,
  stopCodesMatch,
  trackPlatformLabel,
  tripNumbersMatch,
  tripDestinationArrivalTimes,
  tripOriginDepartureTimes,
  liveTrainUsable,
  tripScheduleCancelled,
} from "./go-transit.js";
import { isScheduledOnlyTrip } from "./push-policy.js";
import { stationDistanceKm, trainDistanceToOriginKm } from "./station-coords.js";
import { decodeSwiftDate, encodeSwiftDate, nowSwiftDate } from "./swift-date.js";
import type { ContentState, TripReminderPayload, TripSnapshot, TripStatusKey } from "./types.js";

export function statusKeyFromLabel(label: string | null | undefined): TripStatusKey {
  const raw = (label ?? "").trim().toLowerCase();
  if (raw.includes("cancel") || raw === "c") return "cancelled";
  if (raw.includes("arrived")) return "arrived";
  if (raw.includes("unavailable")) return "trackingUnavailable";
  if (raw.includes("boarding") || raw === "b") return "boarding";
  if (raw.includes("departed") || raw === "x") return "departed";
  if (raw.includes("delay") || raw.includes("late") || raw === "d") return "delayed";
  if (raw.includes("early") || raw === "e") return "early";
  if (raw === "scheduled") return "scheduled";
  return "onTime";
}

const DEPARTURE = {
  onTime: "On Time",
  early: "Early",
  delayed: "Delayed",
  cancelled: "Cancelled",
  boarding: "Boarding",
  departed: "Departed",
  trackingUnavailable: "Live tracking unavailable",
} as const;

function resolvedStopCodes(payload: TripReminderPayload): string[] {
  if (payload.stopCodes && payload.stopCodes.length >= 2) return payload.stopCodes;
  return [payload.fromCode, payload.toCode];
}

const TRACK_SEGMENTS = new Set([
  "SCOT", "KING", "HBCH", "CNDA", "BATH", "BATHE", "STWE", "PAWE", "CHEV", "SNDS", "HALS", "DON"
]);

export function canonicalPassengerCode(raw: string): string {
  const code = raw.trim().toUpperCase();
  if (!code || TRACK_SEGMENTS.has(code)) return "";
  // Glance 4-letter passenger aliases. Track segments stay unmatched.
  if (code === "DANF") return "DA";
  const aliases: Record<string, string> = {
    MM: "MI",
    LB: "LO",
    PC: "PO",
    EL: "EG",
    PI: "PIN",
    UV: "UI",
    LV: "LI",
    KN: "KE",
    CN: "CE",
    SV: "ST",
    DX: "DI",
    CV: "CO",
    SS: "SR",
    MW: "ME",
    LG: "LS",
    BS: "BA",
  };
  return aliases[code] ?? code;
}

function preferredStopCodes(payloadCodes: string[], scheduleCodes: string[]): string[] {
  const payload = payloadCodes.filter((code) => code.trim().length > 0);
  const schedule = scheduleCodes.filter((code) => code.trim().length > 0);
  if (schedule.length > payload.length) return schedule;
  if (payload.length >= 2) return payload;
  if (schedule.length >= 2) return schedule;
  return payload;
}

export function corridorStopCodesFromStops(
  stops: Array<Record<string, unknown>>,
  fromCode: string,
  toCode: string,
  referenceSwift: number
): string[] {
  return corridorFromStops(stops, fromCode, toCode, referenceSwift).codes;
}

/** `times` is empty unless every corridor stop has a timetable time. */
export function corridorFromStops(
  stops: Array<Record<string, unknown>>,
  fromCode: string,
  toCode: string,
  referenceSwift: number
): { codes: string[]; times: number[] } {
  const codes: string[] = [];
  const times: Array<number | null> = [];
  const seen = new Set<string>();
  const ordered = stops.map(stop => {
    let time = tripOriginDepartureTimes(stop, referenceSwift).scheduled
      ?? tripDestinationArrivalTimes(stop, referenceSwift).scheduled;
    // Clock-only after-midnight rows can precede the origin in the API array.
    if (time !== null && time < referenceSwift - 12 * 3600) time += 86400;
    return { stop, time };
  }).sort((a, b) => (a.time ?? Infinity) - (b.time ?? Infinity));
  for (const { stop, time } of ordered) {
    const raw = String(
      (stop.Code as string | undefined) ?? (stop.StopCode as string | undefined) ?? ""
    );
    const key = canonicalPassengerCode(raw);
    if (!key || seen.has(key)) continue;
    seen.add(key);
    codes.push(key);
    times.push(time);
  }
  const from = canonicalPassengerCode(fromCode);
  const to = canonicalPassengerCode(toCode);
  const start = codes.findIndex((code) => code === from);
  const end = codes.lastIndexOf(to);
  if (start < 0 || end < 0 || start > end) return { codes: [], times: [] };
  const sliceTimes = times.slice(start, end + 1);
  return {
    codes: codes.slice(start, end + 1),
    times: sliceTimes.every((t) => t !== null) ? (sliceTimes as number[]) : [],
  };
}

/**
 * GO pads a trip's timetable into its last station (6935: 9 min for the 5.5 km from Barrie
 * South to Allandale Waterfront), but its feeds repeat the current delay at every stop ahead.
 * Take the spare time on that last stretch off the delay. The fastest run is a cautious
 * guess: 10% longer than a straight line at 90 km/h, plus a minute to start and stop.
 * Union is left alone; trains crawl through its approach.
 */
export function terminalRecoveredDelaySeconds(
  delaySeconds: number,
  stopCodes: string[],
  stopTimes: number[] | undefined,
  toCode: string,
  tripLastStopCode: string | null
): number {
  const n = stopCodes.length;
  if (delaySeconds < 60 || n < 2 || stopTimes?.length !== n) return delaySeconds;
  if (!tripLastStopCode || !stopCodesMatch(tripLastStopCode, toCode)) return delaySeconds;
  if (!stopCodesMatch(stopCodes[n - 1], toCode) || canonicalPassengerCode(toCode) === "UN") return delaySeconds;
  const km = stationDistanceKm(canonicalPassengerCode(stopCodes[n - 2]), canonicalPassengerCode(toCode));
  const scheduled = stopTimes[n - 1] - stopTimes[n - 2];
  if (km == null || !Number.isFinite(scheduled) || scheduled <= 0) return delaySeconds;
  const fastestRun = (km * 1.1 / 90) * 3600 + 60;
  return Math.max(0, delaySeconds - Math.max(0, scheduled - fastestRun));
}

/**
 * GO never reports a train stopped at its last station (none of 354 trips on Nov 24), so
 * the "at destination" check cannot fire there. Call the trip arrived when the train is
 * within 300 m of it, or drops out of the feed after leaving the stop before it.
 */
export function terminalArrivalReached(params: {
  toCode: string;
  tripLastStopCode: string | null;
  trainPresent: boolean;
  trainDistanceKm: number | null;
  previousNextStopCode: string | null | undefined;
  previousStatusLabel: string | null | undefined;
  scheduledArrival: number;
  now: number;
}): boolean {
  const { toCode, tripLastStopCode } = params;
  if (!tripLastStopCode || !stopCodesMatch(tripLastStopCode, toCode)) return false;
  if (/cancel/i.test(params.previousStatusLabel ?? "")) return false;
  if (params.trainPresent) return params.trainDistanceKm != null && params.trainDistanceKm <= 0.3;
  return stopCodesMatch(params.previousNextStopCode, toCode) && params.now >= params.scheduledArrival - 15 * 60;
}

/** Last stop whose timetable time (moved by the live arrival delay) is behind us. */
export function scheduledStopFloor(stopTimes: number[], arrivalDate: number, now: number): number | null {
  if (stopTimes.length < 2) return null;
  for (let i = 1; i < stopTimes.length; i++) {
    if (stopTimes[i] < stopTimes[i - 1]) return null;
  }
  const shift = Math.max(0, arrivalDate - stopTimes[stopTimes.length - 1]);
  let passed = -1;
  stopTimes.forEach((time, index) => {
    if (time + shift + 30 <= now) passed = index;
  });
  return Math.min(passed, stopTimes.length - 2);
}

function alignedStopTimes(stopCodes: string[], corridorCodes: string[], corridorTimes: number[]): number[] | null {
  if (stopCodes.length < 2 || corridorCodes.length !== corridorTimes.length) return null;
  const times: number[] = [];
  for (const code of stopCodes) {
    const index = corridorCodes.findIndex((c) => canonicalPassengerCode(c) === canonicalPassengerCode(code));
    if (index < 0) return null;
    times.push(corridorTimes[index]);
  }
  return times;
}

function lastPassedIndex(
  stopCodes: string[],
  atStationCode: string | null | undefined,
  prevStopCode: string | null | undefined,
  nextStopCode: string | null | undefined
): { lastPassed: number; matched: boolean } {
  if (stopCodes.length === 0) return { lastPassed: -1, matched: false };
  const normalized = stopCodes.map((code) => canonicalPassengerCode(code));

  const indexOf = (raw: string | null | undefined): number | null => {
    if (!raw) return null;
    const code = canonicalPassengerCode(raw);
    if (!code) return null;
    const idx = normalized.findIndex((stop) => stop === code);
    return idx >= 0 ? idx : null;
  };

  const at = indexOf(atStationCode);
  if (at !== null) return { lastPassed: at - 1, matched: true };
  const prev = indexOf(prevStopCode);
  if (prev !== null) return { lastPassed: prev, matched: true };
  const next = indexOf(nextStopCode);
  if (next !== null && next > 0) {
    // Glance Next alone flaps mid-corridor (3519: Next=MD before Bloor) and at
    // the terminator (1017). Require Prev to be the stop immediately before Next.
    const prevAdjacent = indexOf(prevStopCode);
    if (prevAdjacent !== null && prevAdjacent === next - 1) {
      return { lastPassed: prevAdjacent, matched: true };
    }
    return { lastPassed: -1, matched: false };
  }
  return { lastPassed: -1, matched: false };
}

function monotonicLastPassedIndex(
  computed: number,
  previous: number,
  stopCount: number,
  departureDate: number,
  arrivalDate: number,
  now: number,
  glanceMatchedPassengerStop: boolean
): number {
  if (glanceMatchedPassengerStop) {
    return computed;
  }

  if (stopCount < 2 || previous < 0) return computed;

  return Math.max(computed, previous);
}

/** Mirrors LiveActivityContentStateBuilder.timeProgressFloor. */
export function timeProgressFloor(
  stopCount: number,
  departureDate: number,
  arrivalDate: number,
  now: number,
  stopTimes: number[] | null = null
): number {
  if (stopCount < 2) return -1;
  const total = arrivalDate - departureDate;
  if (total <= 60) return -1;
  const elapsed = now - departureDate;
  if (elapsed <= 0) return -1;
  if (now >= arrivalDate) return stopCount - 1;
  if (stopTimes && stopTimes.length === stopCount) {
    const floor = scheduledStopFloor(stopTimes, arrivalDate, now);
    if (floor !== null) return floor;
  }
  const fraction = Math.min(Math.max(elapsed / total, 0), 0.99);
  return Math.min(Math.max(Math.floor(fraction * (stopCount - 1)), 0), stopCount - 2);
}

const TRAIN_AT_ORIGIN_THRESHOLD_KM = 0.3;
const ORIGIN_DWELL_GRACE_SECONDS = 120;
const LATE_ORIGIN_DWELL_GRACE_SECONDS = 300;
/**
 * How long past the expected departure GO's "next stop = boarding stop" keeps the card
 * before departure. Bounded so a frozen glance (3012, Nov 16) can't hold it forever.
 */
const APPROACHING_ORIGIN_HOLD_SECONDS = 300;

/** GO has the train moving toward the boarding stop: next stop is the origin, not there yet. */
function approachingOriginCodes(
  fromCode: string,
  atStationCode: string | null | undefined,
  nextStopCode: string | null | undefined,
  isInMotion: boolean | null | undefined
): boolean {
  const from = canonicalPassengerCode(fromCode);
  return isInMotion === true && !!from &&
    canonicalPassengerCode(nextStopCode ?? "") === from &&
    canonicalPassengerCode(atStationCode ?? "") !== from;
}

function isStoppedAtOrigin(
  fromCode: string,
  atStationCode: string | null | undefined,
  isInMotion: boolean | null | undefined
): boolean {
  if (!atStationCode) return false;
  return (
    canonicalPassengerCode(atStationCode) === canonicalPassengerCode(fromCode) &&
    isInMotion === false
  );
}

/** Moving and away from the origin: a cancelled trip that GO has put back into service. */
function glanceShowsTrainRunning(train: ActiveTrainRecord | null | undefined, fromCode: string): boolean {
  if (!train || train.IsInMotion !== true) return false;
  const at = train.AtStationCode?.trim() ?? "";
  return !at || canonicalPassengerCode(at) !== canonicalPassengerCode(fromCode);
}

/** Strong leave evidence — never trust glance Next alone (1037 Appleby flap). */
function hasEvidenceLeftBoardingOrigin(
  stopCodes: string[],
  fromIndex: number,
  fromCode: string,
  atStationCode: string | null | undefined,
  prevStopCode: string | null | undefined,
  isInMotion: boolean | null | undefined,
  departureDate: number,
  trainDistanceToOriginKm: number | null | undefined,
  statusLabel: string | null | undefined,
  now: number,
  previousLastPassedIndex = -1,
  delayMinutes: number | null = null,
  nextStopCode: string | null = null
): boolean {
  if ((statusLabel ?? "").toLowerCase() === "departed" || statusKeyFromLabel(statusLabel) === "departed") {
    return true;
  }
  // Trains don't reverse: once a poll proved the train left, a between-stations
  // poll with a "Delayed" status must not snap it back before the origin.
  if (previousLastPassedIndex >= fromIndex) {
    return true;
  }
  const prevIndex = (() => {
    const code = canonicalPassengerCode(prevStopCode ?? "");
    return code ? stopCodes.findIndex((stop) => canonicalPassengerCode(stop) === code) : -1;
  })();
  if (prevIndex > fromIndex && now >= departureDate - 120) {
    return true;
  }
  // 2726 (Nov 17): GO still had the train moving ME→SR at 08:54, but the clock grace
  // below flipped it to departed a minute before it reached Streetsville.
  if (approachingOriginCodes(fromCode, atStationCode, nextStopCode, isInMotion) &&
      now < departureDate + APPROACHING_ORIGIN_HOLD_SECONDS) {
    return false;
  }

  if (isStoppedAtOrigin(fromCode, atStationCode, isInMotion)) {
    return false;
  }
  // GO keeps At=origin with IsInMotion=true while a late train dwells at the platform
  // (Nov 13 QA: 1007 at Union, 1110 at Clarkson, 9009 at Pickering). Only trust motion
  // at the origin once the departure is clearly overdue. A late train's live delay trails
  // the dwell by 2-3 min, so it needs a longer grace (9029 sat 33 min at Pickering), while
  // a stale At on a train that really left (1239, +1m) still clears after the short one.
  const atOriginGrace = (delayMinutes ?? 0) >= 3 ? LATE_ORIGIN_DWELL_GRACE_SECONDS : ORIGIN_DWELL_GRACE_SECONDS;
  if (
    canonicalPassengerCode(atStationCode ?? "") === canonicalPassengerCode(fromCode) &&
    now < departureDate + atOriginGrace
  ) {
    return false;
  }

  // Motion well before departure is positioning for boarding. Once due, stale
  // origin GPS/distance must not hide the train rolling away (trip 1239).
  const preDeparture = now < departureDate - 60;
  if (preDeparture && (
    canonicalPassengerCode(atStationCode ?? "") === canonicalPassengerCode(fromCode) ||
    (trainDistanceToOriginKm != null && trainDistanceToOriginKm > TRAIN_AT_ORIGIN_THRESHOLD_KM)
  )) return false;

  const at = (() => {
    const code = canonicalPassengerCode(atStationCode ?? "");
    if (!code) return null;
    const idx = stopCodes.findIndex(
      (stop) => canonicalPassengerCode(stop) === code
    );
    return idx >= 0 ? idx : null;
  })();

  if (at !== null) {
    if (at > fromIndex) return true;
    if (at < fromIndex) return false;
  }
  if (preDeparture) return false;

  if (
    isInMotion === true &&
    canonicalPassengerCode(prevStopCode ?? "") ===
      canonicalPassengerCode(fromCode)
  ) {
    return true;
  }
  // Motion alone can't tell a train approaching the stop from one leaving it (Nov 13 QA:
  // 6316, 9021, 7421, 3022 a minute short of the stop at departure time), so the clock
  // needs the dwell grace. Prev=origin above still catches a real leave immediately.
  if (
    isInMotion === true &&
    now >= departureDate + ORIGIN_DWELL_GRACE_SECONDS
  ) {
    return true;
  }

  return false;
}

/** Timetable departure moved by the live delay; never earlier than the timetable. */
export function expectedDeparture(
  scheduled: number,
  glanceDelaySeconds: number | null,
  nextServiceDeparture: number | null
): number {
  let expected = scheduled;
  if (glanceDelaySeconds != null && glanceDelaySeconds >= 60) {
    expected = Math.max(expected, scheduled + glanceDelaySeconds);
  }
  // NextService can match the wrong trip after leave; ignore absurd predictions.
  if (nextServiceDeparture != null && nextServiceDeparture - scheduled <= 45 * 60) {
    expected = Math.max(expected, nextServiceDeparture);
  }
  return expected;
}

/**
 * When to tell a rider to be on the platform. GO's delay predictions shrink as a late train
 * makes up time, so counting to the prediction made a rider miss trip 3860 (+3m predicted,
 * left +1.5m). Under 5 min late counts to the timetable; later keeps a 2-min buffer.
 * Mirrors `DepartureBoardBy` in TripReminderModels.swift.
 */
export function boardByDepartureSeconds(scheduled: number, predicted: number): number {
  if (predicted - scheduled < 5 * 60) return Math.min(scheduled, predicted);
  return predicted - 2 * 60;
}

/** The predicted departure behind a pushed state (its `departureDate` may be board-by). */
export function liveDepartureOf(state: Pick<ContentState, "departureDate" | "liveDepartureDate">): number {
  return state.liveDepartureDate ?? state.departureDate;
}

function nextServiceComputedDeparture(
  match: Record<string, unknown>,
  payload: TripReminderPayload
): number | null {
  return snapToTripDay(
    dateFromTransitTime(
      (match.ComputedDepartureTime as string | undefined) ??
        (match.EstimatedTime as string | undefined),
      payload.departureDate
    ),
    payload.departureDate
  );
}

function previousPassedOrigin(previous: ContentState | null, fromCode: string): boolean {
  if (!previous?.stopCodes?.length || previous.lastPassedIndex == null) return false;
  const fromIndex = previous.stopCodes.findIndex(
    (code) => canonicalPassengerCode(code) === canonicalPassengerCode(fromCode)
  );
  return fromIndex >= 0 && previous.lastPassedIndex >= fromIndex;
}

/** GO places the train at or beyond a stop after the boarding stop. */
export function glanceIsPastOrigin(
  train: ActiveTrainRecord | null,
  corridor: string[],
  fromCode: string
): boolean {
  if (!train) return false;
  const indexOf = (raw: unknown): number => {
    const code = canonicalPassengerCode(typeof raw === "string" ? raw.trim() : "");
    return code ? corridor.findIndex((stop) => canonicalPassengerCode(stop) === code) : -1;
  };
  const fromIndex = indexOf(fromCode);
  if (fromIndex < 0) return false;
  const at = indexOf(train.AtStationCode);
  const prev = indexOf(train.PrevStopCode);
  if (at > fromIndex || prev > fromIndex) return true;
  return train.IsInMotion === true && prev === fromIndex && at !== fromIndex;
}

function clampLastPassedBeforeLeave(
  lastPassed: number,
  stopCodes: string[],
  fromCode: string,
  snapshot: TripSnapshot,
  now: number,
  previousLastPassedIndex = -1
): number {
  const fromIndex = stopCodes.findIndex(
    (code) =>
      canonicalPassengerCode(code) === canonicalPassengerCode(fromCode)
  );
  if (fromIndex < 0) return lastPassed;
  if (
    hasEvidenceLeftBoardingOrigin(
      stopCodes,
      fromIndex,
      fromCode,
      snapshot.atStationCode,
      snapshot.prevStopCode,
      snapshot.isInMotion,
      snapshot.departureDate,
      snapshot.trainDistanceToOriginKm,
      snapshot.statusLabel,
      now,
      previousLastPassedIndex,
      Number(snapshot.statusDetail?.match(/^\+(\d+)/)?.[1] ?? 0),
      snapshot.nextStopCode ?? null
    )
  ) {
    // Leave evidence must advance past the origin even while GO keeps At=origin.
    // Otherwise the clamp permits departure but leaves the boarding index at -1.
    return Math.max(lastPassed, fromIndex);
  }
  return Math.min(lastPassed, fromIndex - 1);
}

function applyTrainDistanceToOrigin(
  snapshot: TripSnapshot,
  fromCode: string,
  preDeparture: boolean
): void {
  if (!preDeparture) {
    snapshot.trainDistanceToOriginKm = null;
    return;
  }

  if (isStoppedAtOrigin(fromCode, snapshot.atStationCode, snapshot.isInMotion)) {
    snapshot.trainDistanceToOriginKm = 0;
    return;
  }

  const km = trainDistanceToOriginKm(
    snapshot.trainLatitude,
    snapshot.trainLongitude,
    fromCode
  );
  if (km != null) {
    snapshot.trainDistanceToOriginKm = km;
  }
}

/**
 * `boardByCountdown`: the registering app reads `liveDepartureDate` (it sends
 * `scheduledDepartureDate`). Older builds treat `departureDate` as the real departure and
 * would flip to "Departed" early, so they keep the predicted time.
 */
export function buildContentState(
  snapshot: TripSnapshot,
  payload: TripReminderPayload,
  kind: ContentState["kind"],
  previousLastPassedIndex = -1,
  boardByCountdown = false
): ContentState {
  const stopCodes = preferredStopCodes(
    resolvedStopCodes(payload),
    snapshot.corridorStopCodes ?? []
  );
  const glance = lastPassedIndex(
    stopCodes,
    snapshot.atStationCode,
    snapshot.prevStopCode,
    snapshot.nextStopCode
  );
  let lastPassed = glance.lastPassed;
  let glanceMatchedPassengerStop = glance.matched;

  if (
    canonicalPassengerCode(snapshot.atStationCode ?? "") ===
    canonicalPassengerCode(payload.fromCode)
  ) {
    lastPassed = -1;
    glanceMatchedPassengerStop = true;
  }

  const now = nowSwiftDate();
  if (
    snapshot.statusLabel.toLowerCase().includes("arrived") ||
    now >= snapshot.arrivalDate ||
    canonicalPassengerCode(snapshot.atStationCode ?? "") ===
      canonicalPassengerCode(payload.toCode)
  ) {
    lastPassed = Math.max(lastPassed, stopCodes.length - 1);
    glanceMatchedPassengerStop = true;
  }

  const clamped = clampLastPassedBeforeLeave(
    lastPassed,
    stopCodes,
    payload.fromCode,
    snapshot,
    now,
    previousLastPassedIndex
  );
  if (clamped < lastPassed) {
    glanceMatchedPassengerStop = true;
  }
  lastPassed = clamped;

  lastPassed = monotonicLastPassedIndex(
    lastPassed,
    previousLastPassedIndex,
    stopCodes.length,
    snapshot.departureDate,
    snapshot.arrivalDate,
    now,
    glanceMatchedPassengerStop
  );

  lastPassed = clampLastPassedBeforeLeave(
    lastPassed,
    stopCodes,
    payload.fromCode,
    snapshot,
    now,
    previousLastPassedIndex
  );

  // GO's feed can go quiet for a whole express run (trip 3975, Oct 20); keep pace with
  // the timetable like the app does, or our pushes overwrite its correct Next stop.
  const fromIndex = stopCodes.findIndex(
    (code) => canonicalPassengerCode(code) === canonicalPassengerCode(payload.fromCode)
  );
  const stopTimes = alignedStopTimes(
    stopCodes,
    snapshot.corridorStopCodes ?? [],
    snapshot.corridorStopTimes ?? []
  );
  if (fromIndex >= 0 && lastPassed >= fromIndex) {
    lastPassed = Math.max(
      lastPassed,
      timeProgressFloor(stopCodes.length, snapshot.departureDate, snapshot.arrivalDate, now, stopTimes)
    );
    // A train GO reports stopped at a stop is still there, whatever the timetable says
    // (Nov 13 QA: 1605 dwelling at Clarkson while the card said Next Oakville).
    const atIndex = snapshot.isInMotion === false && snapshot.atStationCode
      ? stopCodes.findIndex((code) => canonicalPassengerCode(code) === canonicalPassengerCode(snapshot.atStationCode!))
      : -1;
    if (atIndex > fromIndex && atIndex < stopCodes.length - 1) {
      lastPassed = Math.min(lastPassed, atIndex - 1);
    }
  }

  const displayStatus = normalizedTrackingStatusLabel(snapshot);
  const displayKey = statusKeyFromLabel(displayStatus);
  const leftOrigin = (fromIndex >= 0 && lastPassed >= fromIndex)
    || displayKey === "departed" || displayKey === "arrived";
  const scheduledDeparture = snapshot.scheduledDepartureDate ?? payload.departureDate;
  const boardBy = leftOrigin || !boardByCountdown
    ? snapshot.departureDate
    : boardByDepartureSeconds(scheduledDeparture, snapshot.departureDate);

  return {
    kind,
    routeLabel: payload.routeLabel,
    departureDate: boardBy,
    ...(boardBy !== snapshot.departureDate ? { liveDepartureDate: snapshot.departureDate } : {}),
    scheduledDepartureDate: scheduledDeparture,
    arrivalDate: snapshot.arrivalDate,
    lineName: payload.lineName,
    lineCode: payload.lineCode,
    statusLabel: displayStatus,
    statusDetail: displayStatus === "Arrived" ? null : snapshot.statusDetail,
    statusKey: statusKeyFromLabel(displayStatus),
    fromPlatformText: snapshot.fromPlatformText,
    toPlatformText: snapshot.toPlatformText,
    stopPlatforms: snapshot.stopPlatforms ?? {},
    isInMotion: kind === "tracking" ? snapshot.isInMotion : null,
    atStationCode: kind === "tracking" ? snapshot.atStationCode : null,
    atStationName: kind === "tracking" ? snapshot.atStationName : null,
    prevStopCode: kind === "tracking" ? snapshot.prevStopCode : null,
    nextStopCode: kind === "tracking" ? snapshot.nextStopCode : null,
    stopCodes,
    lastPassedIndex: lastPassed,
    trainLatitude: kind === "tracking" ? snapshot.trainLatitude ?? null : null,
    trainLongitude: kind === "tracking" ? snapshot.trainLongitude ?? null : null,
    trainDistanceToOriginKm:
      kind === "tracking" ? snapshot.trainDistanceToOriginKm ?? null : null,
    fromPlatformConfirmed: snapshot.fromPlatformConfirmed ?? null,
    ...(stopTimes ? { stopTimes } : {}),
  };
}

/** Metrolinx reads behind refreshGO; the shadow QA harness shares one set per tick. */
export interface GOFeedSources {
  nextService(stopCode: string): Promise<unknown>;
  tripSchedule(departureSwift: number, tripNumber: string): Promise<unknown | null>;
  activeTrains(): Promise<unknown>;
  unionDepartures(): Promise<unknown>;
}

export const liveGOFeeds: GOFeedSources = {
  nextService: fetchNextService,
  tripSchedule: (departureSwift, tripNumber) => fetchTripScheduleForServiceDay(departureSwift, tripNumber),
  activeTrains: fetchActiveTrains,
  unionDepartures: fetchUnionDepartures,
};

export async function refreshTripSnapshot(
  payload: TripReminderPayload,
  previous: ContentState | null = null,
  feeds: GOFeedSources = liveGOFeeds
): Promise<TripSnapshot> {
  if (isScheduledOnlyTrip(payload)) {
    return {
      departureDate: payload.departureDate, arrivalDate: payload.arrivalDate,
      statusLabel: "Live tracking unavailable", statusDetail: "Scheduled times",
      fromPlatformText: payload.platformText, toPlatformText: null, stopPlatforms: {},
      isInMotion: null, atStationCode: null, atStationName: null,
      prevStopCode: null, nextStopCode: null, corridorStopCodes: payload.stopCodes ?? [],
    };
  }
  if ((payload.lineCode ?? "").toUpperCase() === "UP") {
    return refreshUPExpress(payload);
  }
  return refreshGO(payload, previous, feeds);
}

async function refreshGO(
  payload: TripReminderPayload,
  previous: ContentState | null,
  feeds: GOFeedSources
): Promise<TripSnapshot> {
  const fromUnionBeforeLeave =
    canonicalPassengerCode(payload.fromCode) === "UN" &&
    payload.tripNumber != null &&
    nowSwiftDate() < payload.departureDate + 15 * 60 &&
    !previousPassedOrigin(previous, payload.fromCode);
  const [nextRaw, trackRaw, glanceRaw, unionRaw] = await Promise.all([
    feeds.nextService(payload.fromCode).catch(() => null),
    payload.tripNumber
      ? feeds.tripSchedule(payload.departureDate, payload.tripNumber).catch(() => null)
      : Promise.resolve(null),
    feeds.activeTrains().catch(() => null),
    fromUnionBeforeLeave ? feeds.unionDepartures().catch(() => null) : Promise.resolve(null),
  ]);

  let snapshot: TripSnapshot = {
    departureDate: previous ? liveDepartureOf(previous) : payload.departureDate,
    arrivalDate: previous?.arrivalDate ?? payload.arrivalDate,
    statusLabel: previous?.statusLabel ?? payload.statusLabel,
    statusDetail: previous?.statusDetail ?? payload.statusDetail,
    fromPlatformText: previous?.fromPlatformText ?? payload.platformText,
    toPlatformText: previous?.toPlatformText ?? null,
    stopPlatforms: previous?.stopPlatforms ?? {},
    isInMotion: previous?.isInMotion ?? null,
    atStationCode: previous?.atStationCode ?? null,
    atStationName: previous?.atStationName ?? null,
    prevStopCode: previous?.prevStopCode ?? null,
    nextStopCode: previous?.nextStopCode ?? null,
    corridorStopCodes: previous?.stopCodes ?? [],
    corridorStopTimes: previous?.stopTimes ?? [],
    fromPlatformConfirmed: previous?.fromPlatformConfirmed === true,
    ...(previous?.scheduledDepartureDate != null ? { scheduledDepartureDate: previous.scheduledDepartureDate } : {}),
  };

  let scheduledDeparture = payload.departureDate;
  let scheduledArrival = payload.arrivalDate;
  let computedDeparture: number | null = null;
  let computedArrival: number | null = null;
  let hasComputedArrival = false;
  let nextDepartureDate: number | null = null;
  // Ghost-train signal: Metrolinx returned a valid response with no stops for this trip+day.
  // A thrown fetch (trackRaw == null) is a transient failure, NOT proof the trip vanished.
  let scheduleAbsent = false;
  let tripLastStopCode: string | null = null;

  if (trackRaw) {
    const stops = findTripStopDictionaries(trackRaw);
    scheduleAbsent = payload.tripNumber != null && stops.length === 0;
    const lastCode = (stops[stops.length - 1]?.Code as string | undefined)?.trim();
    if (lastCode) tripLastStopCode = lastCode;
    for (const stop of stops) {
      const code = (stop.Code as string | undefined) ?? "";
      const label = trackPlatformLabel(stop);
      if (label && code) {
        snapshot.stopPlatforms[canonicalPassengerCode(code)] = label;
      }

      if (stopCodesMatch(code, payload.fromCode)) {
        const raw = tripOriginDepartureTimes(stop, payload.departureDate);
        const times = {
          scheduled: snapToTripDay(raw.scheduled, payload.departureDate),
          computed: snapToTripDay(raw.computed, payload.departureDate),
        };
        if (label) {
          snapshot.fromPlatformText = preferredPlatformText(snapshot.fromPlatformText, label);
        }
        if (trackPlatformIsActual(stop)) snapshot.fromPlatformConfirmed = true;
        if (times.scheduled !== null) {
          scheduledDeparture = times.scheduled;
          snapshot.scheduledDepartureDate = times.scheduled;
          snapshot.departureDate = times.scheduled;
        }
        if (
          times.computed !== null &&
          (times.scheduled === null || Math.abs(times.computed - times.scheduled) >= 45)
        ) {
          computedDeparture = times.computed;
        }
      } else if (stopCodesMatch(code, payload.toCode)) {
        const raw = tripDestinationArrivalTimes(stop, payload.departureDate);
        const times = {
          scheduled: snapToTripDay(raw.scheduled, payload.departureDate, true),
          computed: snapToTripDay(raw.computed, payload.departureDate, true),
        };
        if (label) {
          snapshot.toPlatformText = preferredPlatformText(snapshot.toPlatformText, label);
        }
        if (times.scheduled !== null) {
          scheduledArrival = times.scheduled;
          snapshot.arrivalDate = times.scheduled;
        }
        if (
          times.computed !== null &&
          (times.scheduled === null || Math.abs(times.computed - times.scheduled) >= 45)
        ) {
          computedArrival = times.computed;
          hasComputedArrival = true;
        }
      }
    }
    const corridor = corridorFromStops(stops, payload.fromCode, payload.toCode, payload.departureDate);
    snapshot.corridorStopCodes = corridor.codes;
    snapshot.corridorStopTimes = corridor.times;
  }

  const now = nowSwiftDate();
  const nextMatch = findNextServiceTrip(nextRaw, payload);
  const trains = extractActiveTrains(glanceRaw);
  const matchedTrain = matchActiveTrain(trains, payload);
  const train = matchedTrain && liveTrainUsable(matchedTrain, now) ? matchedTrain : null;
  const glanceLastStop = (train?.LastStopCode as string | undefined)?.trim();
  if (glanceLastStop) tripLastStopCode = glanceLastStop;

  // A late train is still approaching the boarding stop after its timetable time
  // (trip 3760: 4 min behind a freight, flagged departed while short of Brampton).
  const corridorForLeave = preferredStopCodes(resolvedStopCodes(payload), snapshot.corridorStopCodes ?? []);
  const liveDeparture = expectedDeparture(
    scheduledDeparture,
    typeof train?.DelaySeconds === "number" ? train.DelaySeconds : null,
    nextMatch.trip && nextMatch.exactTripNumberMatch ? nextServiceComputedDeparture(nextMatch.trip, payload) : null
  );
  const provenDeparted =
    (previous?.statusLabel ?? "").toLowerCase() === "departed" ||
    previousPassedOrigin(previous, payload.fromCode) ||
    glanceIsPastOrigin(train, corridorForLeave, payload.fromCode);
  // GO still has the train heading into the boarding stop (2726): keep it pre-departure
  // past the clock grace, bounded in case the glance froze.
  const approachingOrigin = !provenDeparted &&
    approachingOriginCodes(payload.fromCode, train?.AtStationCode as string | undefined,
      train?.NextStopCode as string | undefined, train?.IsInMotion) &&
    now < liveDeparture + APPROACHING_ORIGIN_HOLD_SECONDS;
  const preDeparture = !provenDeparted && (liveDeparture > now - 90 || approachingOrigin);
  if (
    provenDeparted &&
    previous != null &&
    liveDepartureOf(previous) > scheduledDeparture &&
    liveDepartureOf(previous) <= scheduledDeparture + 45 * 60
  ) {
    snapshot.departureDate = liveDepartureOf(previous);
  }

  let nextServiceCancelled = false;
  if (nextMatch.trip) {
    const match = nextMatch.trip;
    const computedDate = snapToTripDay(
      dateFromTransitTime(
        (match.ComputedDepartureTime as string | undefined) ??
          (match.EstimatedTime as string | undefined),
        payload.departureDate
      ),
      payload.departureDate
    );
    const scheduledDate = snapToTripDay(
      dateFromTransitTime(
        (match.ScheduledDepartureTime as string | undefined) ??
          (match.ScheduledTime as string | undefined),
        payload.departureDate
      ),
      payload.departureDate
    );

    // Flat rows carry seconds (20:00:00 → 20:00:54); under a minute is not a delay.
    let delayMinutes: number | null = null;
    if (scheduledDate !== null && computedDate !== null && computedDate - scheduledDate >= 60) {
      delayMinutes = Math.round((computedDate - scheduledDate) / 60);
    }
    const status = (match.Status as string | undefined)?.trim().toUpperCase() ?? "";
    // Flat rows put a cancellation in `DepartureStatus` (7428: the card said Boarding for an
    // hour). Its "E" means estimated, not early, so only the C is taken from it.
    const departureStatus = (match.DepartureStatus as string | undefined)?.trim().toUpperCase() ?? "";

    nextServiceCancelled = (status === "C" || departureStatus === "C") && !provenDeparted;
    if (nextServiceCancelled && !preDeparture) {
      snapshot.statusLabel = DEPARTURE.cancelled;
      snapshot.statusDetail = null;
    }
    if (preDeparture) {
      if (nextServiceCancelled) {
        snapshot.statusLabel = DEPARTURE.cancelled;
        snapshot.statusDetail = null;
      } else if (delayMinutes !== null && computedDate !== null) {
        nextDepartureDate = computedDate;
        snapshot.departureDate = computedDate;
        // Shift destination from *scheduled* arrival — never from a live-seeded payload.
        if (!hasComputedArrival) {
          const shift = computedDate - scheduledDeparture;
          snapshot.arrivalDate = scheduledArrival + Math.max(0, shift);
        }
        snapshot.statusLabel = DEPARTURE.delayed;
        snapshot.statusDetail = `+${delayMinutes}m`;
      } else if (status === "D") {
        snapshot.statusLabel = DEPARTURE.delayed;
        snapshot.statusDetail = null;
      } else if (["B", "L", "E"].includes(status)) {
        snapshot.statusLabel = mapStatusLetter(status);
        snapshot.statusDetail = null;
      } else {
        snapshot.statusLabel = DEPARTURE.onTime;
        snapshot.statusDetail = null;
      }
      // A scheduled-only NextService track never overrides a platform we already have.
      const platform = nextMatch.exactTripNumberMatch ? resolvedPlatformFromTrip(match) : null;
      const actual = tripPlatformIsActual(match);
      if (platform && (actual || !snapshot.fromPlatformText?.trim())) {
        snapshot.fromPlatformText = preferredPlatformText(
          snapshot.fromPlatformText,
          platformLabel(platform)
        );
        if (actual) snapshot.fromPlatformConfirmed = true;
      }
    } else if (snapshot.statusLabel === DEPARTURE.delayed && nextMatch.trip) {
      const detail = delayMinutes !== null ? `+${delayMinutes}m` : snapshot.statusDetail;
      snapshot.statusDetail = detail;
      snapshot.statusLabel = DEPARTURE.delayed;
    }
  } else if (
    payload.tripNumber?.trim() &&
    /cancel/i.test(previous?.statusLabel ?? "") &&
    !provenDeparted &&
    !glanceShowsTrainRunning(train, payload.fromCode)
  ) {
    // GO drops a cancelled trip from the board minutes later while the parked train keeps
    // its glance row at the origin (7428 at Union). Absence is not a reinstatement.
    nextServiceCancelled = true;
    snapshot.statusLabel = DEPARTURE.cancelled;
    snapshot.statusDetail = null;
  } else if (!nextServiceCancelled && /cancel/i.test(snapshot.statusLabel)
    && (nextMatch.trip || glanceShowsTrainRunning(train, payload.fromCode))) {
    // GO put the trip back into service; don't carry the previous poll's Cancelled.
    snapshot.statusLabel = provenDeparted ? DEPARTURE.departed : DEPARTURE.onTime;
    snapshot.statusDetail = null;
  }

  // GO's timetable marks a cancelled run "C" (trip 3230 showed On Time: the board had
  // dropped it and a frozen glance row looked like it was running).
  if (!provenDeparted && tripScheduleCancelled(trackRaw)) {
    nextServiceCancelled = true;
    snapshot.statusLabel = DEPARTURE.cancelled;
    snapshot.statusDetail = null;
  }

  // The Union board is the only feed that publishes shared platforms ("5 & 6", trip 3625).
  const unionPlatform = unionRaw && payload.tripNumber
    ? unionBoardPlatforms(unionRaw).get(payload.tripNumber.trim().replace(/^0+(?=.)/, "").toUpperCase())
    : undefined;
  if (unionPlatform) {
    snapshot.fromPlatformText = preferredPlatformText(snapshot.fromPlatformText, unionPlatform);
    snapshot.fromPlatformConfirmed = true;
  }

  if (train) {
    snapshot.isInMotion = train.IsInMotion ?? null;
    const validStops = preferredStopCodes(
      resolvedStopCodes(payload),
      snapshot.corridorStopCodes ?? []
    );
    const at = (train.AtStationCode as string | undefined)?.trim();
    if (at && validStops.some((s) => stopCodesMatch(s, at))) {
      snapshot.atStationCode = at;
      snapshot.atStationName = at;
    } else {
      snapshot.atStationCode = null;
      snapshot.atStationName = null;
    }
    const prev = (train.PrevStopCode as string | undefined)?.trim();
    const next = (train.NextStopCode as string | undefined)?.trim();
    if (prev && validStops.some((s) => stopCodesMatch(s, prev))) snapshot.prevStopCode = prev;
    if (next && validStops.some((s) => stopCodesMatch(s, next))) snapshot.nextStopCode = next;

    if (typeof train.Latitude === "number" && typeof train.Longitude === "number") {
      if (Math.abs(train.Latitude) > 0.01 && Math.abs(train.Longitude) > 0.01) {
        snapshot.trainLatitude = train.Latitude;
        snapshot.trainLongitude = train.Longitude;
      }
    }

    const atDestination = stopCodesMatch(snapshot.atStationCode, payload.toCode) && train.IsInMotion !== true;
    if (atDestination) {
      snapshot.statusLabel = "Arrived";
      snapshot.statusDetail = null;
      snapshot.isInMotion = false;
    } else if (nextServiceCancelled) {
      // A staging glance row must not revive a trip the origin board cancelled.
    } else if (typeof train.DelaySeconds === "number" && train.DelaySeconds >= 60) {
      const arrivalDelay = terminalRecoveredDelaySeconds(train.DelaySeconds,
        preferredStopCodes(resolvedStopCodes(payload), snapshot.corridorStopCodes ?? []),
        snapshot.corridorStopCodes?.length ? snapshot.corridorStopTimes : undefined,
        payload.toCode, tripLastStopCode);
      snapshot.arrivalDate = scheduledArrival + (arrivalDelay >= 60 ? arrivalDelay : 0);
      if (preDeparture) {
        snapshot.departureDate = scheduledDeparture + train.DelaySeconds;
      } else if (!provenDeparted) {
        snapshot.departureDate = liveDeparture;
      }
      // On board, the late figure sits beside the arrival time, so it follows the arrival.
      const shownDelay = preDeparture ? train.DelaySeconds : arrivalDelay;
      if (shownDelay >= 60) {
        snapshot.statusLabel = DEPARTURE.delayed;
        snapshot.statusDetail = `+${Math.max(1, Math.round(shownDelay / 60))}m`;
      } else {
        snapshot.statusLabel = DEPARTURE.departed;
        snapshot.statusDetail = null;
      }
    } else if (typeof train.DelaySeconds === "number" && train.DelaySeconds < 60) {
      // GO reports negative delay while a train is staging at its origin (3539).
      // Match iOS: early boarding must not pull the departure or arrival earlier.
      // Reset both dates from the timetable, including a previously pushed bad ETA.
      snapshot.arrivalDate = scheduledArrival;
      if (preDeparture) {
        snapshot.departureDate = scheduledDeparture;
        snapshot.statusLabel = DEPARTURE.onTime;
        snapshot.statusDetail = null;
      } else if (snapshot.statusLabel === DEPARTURE.early) {
        snapshot.statusLabel = DEPARTURE.onTime;
        snapshot.statusDetail = null;
      }
    }
  }

  // Neither NextService nor ActiveTrains knows this trip → no live confirmation.
  //   • Post-departure with no live feed → tracking unavailable, shown on scheduled times
  //     (trips 1638 / 1040, Nov 15: late Lakeshore West trains GO never reported).
  //   • Also absent from the static Schedule/Trip timetable → "ghost train": flag it even
  //     before departure so a rider isn't shown a confident countdown for a train that may
  //     not be running. Absence from live feeds alone is normal ahead of departure, so we
  //     require a *clean* empty schedule (scheduleAbsent), never a fetch failure.
  if (train == null && nextMatch.trip == null) {
    const isCancelled = snapshot.statusLabel.toLowerCase().includes("cancel");
    if (!isCancelled && (scheduleAbsent || scheduledDeparture <= now)) {
      snapshot.statusLabel = DEPARTURE.trackingUnavailable;
      // A train still in the timetable keeps a readable scheduled countdown; a ghost does not.
      snapshot.statusDetail = scheduleAbsent ? null : "Scheduled times";
      snapshot.scheduleFallback = !scheduleAbsent;
      snapshot.isInMotion = null;
      snapshot.atStationCode = null;
      snapshot.atStationName = null;
      if (scheduleAbsent) {
        snapshot.isUnverifiedGhost = true;
        console.warn(
          `[cron/poll] #${payload.tripNumber ?? "?"} unverified — absent from Schedule/Trip and live feeds ` +
            `(from=${payload.fromCode} to=${payload.toCode} preDeparture=${scheduledDeparture > now ? 1 : 0})`
        );
      }
    }
  }

  const glanceDelaySignificant =
    train != null &&
    typeof train.DelaySeconds === "number" &&
    train.DelaySeconds >= 60;
  if (!glanceDelaySignificant) {
    const showsDelay =
      snapshot.statusLabel === DEPARTURE.delayed ||
      (snapshot.statusDetail?.includes("+") ?? false);
    if (showsDelay) {
      if (computedDeparture !== null) {
        snapshot.departureDate = computedDeparture;
      }
      if (computedArrival !== null) {
        snapshot.arrivalDate = computedArrival;
      }
    }
  }

  if (preDeparture &&
      snapshot.statusLabel !== DEPARTURE.cancelled &&
      snapshot.statusLabel !== DEPARTURE.departed &&
      isStoppedAtOrigin(payload.fromCode, snapshot.atStationCode, snapshot.isInMotion)) {
    snapshot.statusLabel = DEPARTURE.boarding;
    snapshot.statusDetail = null;
  }

  // Before departure the origin board is the live source; a train that hasn't started
  // its run yet has no glance position, which is not a feed failure.
  snapshot.hasLiveUpdate = Boolean(train) || (preDeparture && nextRaw !== null);
  applyTrainDistanceToOrigin(snapshot, payload.fromCode, preDeparture);
  applyClockArrivedIfNeeded(snapshot, payload.toCode);
  const arrivedBefore = /^arrived$/i.test(previous?.statusLabel ?? "");
  if (!preDeparture && snapshot.statusLabel !== "Arrived" && (arrivedBefore || terminalArrivalReached({
    toCode: payload.toCode,
    tripLastStopCode,
    trainPresent: train != null,
    trainDistanceKm: train ? trainDistanceToOriginKm(snapshot.trainLatitude, snapshot.trainLongitude, payload.toCode) : null,
    previousNextStopCode: previous?.nextStopCode,
    previousStatusLabel: previous?.statusLabel,
    scheduledArrival,
    now,
  }))) {
    snapshot.statusLabel = "Arrived";
    snapshot.statusDetail = null;
    snapshot.isInMotion = false;
    snapshot.hasLiveUpdate = true;
    snapshot.scheduleFallback = false;
  }
  // Show when it actually arrived; the session ends two minutes after this.
  if (snapshot.statusLabel === "Arrived") {
    snapshot.arrivalDate = arrivedBefore && previous ? previous.arrivalDate : now;
  }

  return snapshot;
}

function applyClockArrivedIfNeeded(snapshot: TripSnapshot, payloadToCode: string): void {
  if (stopCodesMatch(snapshot.atStationCode, payloadToCode) && snapshot.isInMotion !== true) {
    if (snapshot.statusLabel.toLowerCase().includes("cancel")) return;
    snapshot.statusLabel = "Arrived";
    snapshot.statusDetail = null;
    snapshot.isInMotion = false;
  }
}

function normalizedTrackingStatusLabel(snapshot: TripSnapshot): string {
  return snapshot.statusLabel;
}

function mapStatusLetter(status: string): string {
  switch (status.toUpperCase()) {
    case "C":
      return DEPARTURE.cancelled;
    case "B":
      return DEPARTURE.boarding;
    case "L":
      return DEPARTURE.departed;
    case "E":
      return DEPARTURE.early;
    default:
      return DEPARTURE.onTime;
  }
}

function findNextServiceTrip(
  data: unknown,
  payload: TripReminderPayload
): { trip: Record<string, unknown> | null; exactTripNumberMatch: boolean } {
  const trips = extractNextServiceTrips(data, payload.fromCode);
  if (payload.tripNumber) {
    const exact = trips.find((trip) =>
      tripNumbersMatch(trip.TripNumber as string | undefined, payload.tripNumber)
    );
    if (exact) return { trip: exact, exactTripNumberMatch: true };
    if (payload.tripNumber.trim()) return { trip: null, exactTripNumberMatch: false };
  }

  // Without a trip number, only an unambiguous same-line row timetabled within 2 minutes
  // counts: a "closest" row is often the opposite direction or the next train.
  const lineCode = normalizedLineCode(payload.lineCode);
  const candidates = trips.filter((trip) => {
    if (lineCode && normalizedLineCode(trip.LineCode as string | undefined) !== lineCode) return false;
    const scheduled = snapToTripDay(
      dateFromTransitTime(
        (trip.ScheduledDepartureTime as string | undefined) ?? (trip.ScheduledTime as string | undefined),
        payload.departureDate
      ),
      payload.departureDate
    );
    return scheduled !== null && Math.abs(scheduled - payload.departureDate) <= 120;
  });
  return { trip: candidates.length === 1 ? candidates[0] : null, exactTripNumberMatch: false };
}

function normalizedLineCode(raw: string | null | undefined): string {
  const code = (raw ?? "").trim().toUpperCase();
  return code === "GT" ? "KI" : code;
}

async function refreshUPExpress(payload: TripReminderPayload): Promise<TripSnapshot> {
  let snapshot: TripSnapshot = {
    departureDate: payload.departureDate,
    arrivalDate: payload.arrivalDate,
    statusLabel: payload.statusLabel,
    statusDetail: payload.statusDetail,
    fromPlatformText: null,
    toPlatformText: null,
    stopPlatforms: {},
    isInMotion: null,
    atStationCode: null,
    atStationName: null,
    prevStopCode: null,
    nextStopCode: null,
    corridorStopCodes: resolvedStopCodes(payload),
  };

  const [updatesRaw, vehiclesRaw] = await Promise.all([
    fetchUPTripUpdates().catch(() => null),
    fetchUPVehiclePositions().catch(() => null),
  ]);

  const overlay = matchUPTripOverlay(updatesRaw, payload);
  if (overlay) {
    if (overlay.isCancelled) {
      snapshot.statusLabel = DEPARTURE.cancelled;
      snapshot.statusDetail = null;
    } else {
      const fromLive = overlay.predictedDepartByStop[payload.fromCode];
      const toLive = overlay.predictedDepartByStop[payload.toCode];
      if (fromLive !== undefined) {
        const shift = fromLive - payload.departureDate;
        snapshot.departureDate = fromLive;
        snapshot.arrivalDate = toLive ?? payload.arrivalDate + Math.max(0, shift);
      } else if (toLive !== undefined) {
        snapshot.arrivalDate = toLive;
      }

      if (overlay.delaySeconds >= 60) {
        const minutes = Math.max(1, Math.round(overlay.delaySeconds / 60));
        snapshot.statusLabel = DEPARTURE.delayed;
        snapshot.statusDetail = `+${minutes}m`;
      } else if (overlay.delaySeconds <= -60) {
        snapshot.statusLabel = DEPARTURE.early;
        snapshot.statusDetail = null;
      } else if (snapshot.departureDate < nowSwiftDate()) {
        snapshot.statusLabel = DEPARTURE.departed;
        snapshot.statusDetail = null;
      } else {
        snapshot.statusLabel = DEPARTURE.onTime;
        snapshot.statusDetail = null;
      }
    }
  }

  const motion = matchUPVehicleMotion(vehiclesRaw, payload);
  snapshot.hasLiveUpdate = Boolean(overlay || motion);
  if (motion) {
    snapshot.isInMotion = motion.isInMotion;
    snapshot.atStationCode = motion.atStationCode;
    snapshot.atStationName = motion.atStationName;
    snapshot.prevStopCode = motion.prevStopCode;
    snapshot.nextStopCode = motion.nextStopCode;
  }

  return snapshot;
}

function matchUPTripOverlay(
  data: unknown,
  payload: TripReminderPayload
): {
  isCancelled: boolean;
  delaySeconds: number;
  predictedDepartByStop: Record<string, number>;
} | null {
  const root = data as { entity?: Array<Record<string, unknown>> };
  const entities = root.entity ?? [];
  for (const entity of entities) {
    const update = entity.trip_update as Record<string, unknown> | undefined;
    if (!update) continue;
    const trip = update.trip as Record<string, unknown> | undefined;
    const tripID = (trip?.trip_id as string | undefined) ?? (entity.id as string | undefined);
    if (!tripID || !tripNumbersMatch(tripID, payload.tripNumber)) continue;

    const relationship = ((trip?.schedule_relationship as string | undefined) ?? "").toUpperCase();
    const isCancelled = relationship === "CANCELED" || relationship === "CANCELLED";
    const predictedDepartByStop: Record<string, number> = {};
    let maxAbsDelay = 0;
    const stopUpdates = (update.stop_time_update as Array<Record<string, unknown>> | undefined) ?? [];
    for (const stu of stopUpdates) {
      const stopID = stu.stop_id as string | undefined;
      if (!stopID) continue;
      const departure = stu.departure as Record<string, unknown> | undefined;
      const arrival = stu.arrival as Record<string, unknown> | undefined;
      const event = departure ?? arrival;
      if (event?.time !== undefined) {
        predictedDepartByStop[stopID] = encodeSwiftDate(new Date(Number(event.time) * 1000));
      }
      if (typeof event?.delay === "number") {
        maxAbsDelay = Math.abs(event.delay) > Math.abs(maxAbsDelay) ? event.delay : maxAbsDelay;
      }
    }
    if (typeof update.delay === "number" && Math.abs(update.delay) > Math.abs(maxAbsDelay)) {
      maxAbsDelay = update.delay;
    }
    return { isCancelled, delaySeconds: maxAbsDelay, predictedDepartByStop };
  }
  return null;
}

function matchUPVehicleMotion(
  data: unknown,
  payload: TripReminderPayload
): {
  isInMotion: boolean | null;
  atStationCode: string | null;
  atStationName: string | null;
  prevStopCode: string | null;
  nextStopCode: string | null;
} | null {
  if (!payload.tripNumber) return null;
  const root = data as { entity?: Array<Record<string, unknown>> };
  const entities = root.entity ?? [];
  const vehicleEntity = entities.find((entity) => {
    const vehicle = entity.vehicle as Record<string, unknown> | undefined;
    const trip = vehicle?.trip as Record<string, unknown> | undefined;
    return tripNumbersMatch(trip?.trip_id as string | undefined, payload.tripNumber);
  });
  if (!vehicleEntity) return null;
  const vehicle = vehicleEntity.vehicle as Record<string, unknown>;
  const status = ((vehicle.current_status as string | undefined) ?? "").toUpperCase();
  const stopID = ((vehicle.stop_id as string | undefined) ?? "").trim().toUpperCase();
  const stopCodes = resolvedStopCodes(payload).map((code) => code.trim().toUpperCase());

  const motion = {
    isInMotion: null as boolean | null,
    atStationCode: null as string | null,
    atStationName: null as string | null,
    prevStopCode: null as string | null,
    nextStopCode: null as string | null,
  };

  if (status === "STOPPED_AT" && stopID) {
    motion.isInMotion = false;
    const matched = stopCodes.find((c) => stopCodesMatch(c, stopID));
    if (matched) {
      motion.atStationCode = matched;
      motion.atStationName = matched;
    }
  } else if (stopID) {
    motion.isInMotion = true;
    const matched = stopCodes.find((c) => stopCodesMatch(c, stopID));
    if (matched) {
      motion.nextStopCode = matched;
      const index = stopCodes.indexOf(matched);
      if (index > 0) motion.prevStopCode = stopCodes[index - 1];
    }
  } else {
    const position = vehicle.position as Record<string, unknown> | undefined;
    if (typeof position?.speed === "number") {
      motion.isInMotion = position.speed > 0.5;
    }
  }
  return motion;
}

export function shouldEndSession(
  payload: TripReminderPayload,
  snapshot: TripSnapshot,
  kind: ContentState["kind"],
  now = nowSwiftDate()
): boolean {
  const postArrivalGrace = 2 * 60;
  if (kind === "tracking") {
    // End after a short “Arrived” frame — do not require glance or statusLabel sync.
    return now > snapshot.arrivalDate + postArrivalGrace;
  }
  if (now > payload.departureDate + 5 * 60) return true;
  return false;
}
