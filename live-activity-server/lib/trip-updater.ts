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
  fetchUPTripUpdates,
  fetchUPVehiclePositions,
  findTripStopDictionaries,
  matchActiveTrain,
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
} from "./go-transit.js";
import { isScheduledOnlyTrip } from "./push-policy.js";
import { trainDistanceToOriginKm } from "./station-coords.js";
import { decodeSwiftDate, encodeSwiftDate, nowSwiftDate } from "./swift-date.js";
import type { ContentState, TripReminderPayload, TripSnapshot } from "./types.js";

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
  const codes: string[] = [];
  const seen = new Set<string>();
  const ordered = stops.map(stop => {
    let time = tripOriginDepartureTimes(stop, referenceSwift).scheduled
      ?? tripDestinationArrivalTimes(stop, referenceSwift).scheduled;
    // Clock-only after-midnight rows can precede the origin in the API array.
    if (time !== null && time < referenceSwift - 12 * 3600) time += 86400;
    return { stop, time };
  }).sort((a, b) => (a.time ?? Infinity) - (b.time ?? Infinity));
  for (const { stop } of ordered) {
    const raw = String(
      (stop.Code as string | undefined) ?? (stop.StopCode as string | undefined) ?? ""
    );
    const key = canonicalPassengerCode(raw);
    if (!key || seen.has(key)) continue;
    seen.add(key);
    codes.push(key);
  }
  const from = canonicalPassengerCode(fromCode);
  const to = canonicalPassengerCode(toCode);
  const start = codes.findIndex((code) => code === from);
  const end = codes.lastIndexOf(to);
  if (start < 0 || end < 0 || start > end) return [];
  return codes.slice(start, end + 1);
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
  now: number
): number {
  if (stopCount < 2) return -1;
  const total = arrivalDate - departureDate;
  if (total <= 60) return -1;
  const elapsed = now - departureDate;
  if (elapsed <= 0) return -1;
  if (now >= arrivalDate) return stopCount - 1;
  const fraction = Math.min(Math.max(elapsed / total, 0), 0.99);
  return Math.min(Math.max(Math.floor(fraction * (stopCount - 1)), 0), stopCount - 2);
}

const TRAIN_AT_ORIGIN_THRESHOLD_KM = 0.3;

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
  previousLastPassedIndex = -1
): boolean {
  if ((statusLabel ?? "").toLowerCase() === "departed") {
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

  if (isStoppedAtOrigin(fromCode, atStationCode, isInMotion)) {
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
  if (
    isInMotion === true &&
    now >= departureDate - 30
  ) {
    return true;
  }

  return false;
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
      previousLastPassedIndex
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

export function buildContentState(
  snapshot: TripSnapshot,
  payload: TripReminderPayload,
  kind: ContentState["kind"],
  previousLastPassedIndex = -1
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
  if (fromIndex >= 0 && lastPassed >= fromIndex) {
    lastPassed = Math.max(
      lastPassed,
      timeProgressFloor(stopCodes.length, snapshot.departureDate, snapshot.arrivalDate, now)
    );
  }

  const displayStatus = normalizedTrackingStatusLabel(snapshot);

  return {
    kind,
    routeLabel: payload.routeLabel,
    departureDate: snapshot.departureDate,
    arrivalDate: snapshot.arrivalDate,
    lineName: payload.lineName,
    lineCode: payload.lineCode,
    statusLabel: displayStatus,
    statusDetail: displayStatus === "Arrived" ? null : snapshot.statusDetail,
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
  };
}

export async function refreshTripSnapshot(
  payload: TripReminderPayload,
  previous: ContentState | null = null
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
  return refreshGO(payload, previous);
}

async function refreshGO(
  payload: TripReminderPayload,
  previous: ContentState | null
): Promise<TripSnapshot> {
  const [nextRaw, trackRaw, glanceRaw] = await Promise.all([
    fetchNextService(payload.fromCode).catch(() => null),
    payload.tripNumber
      ? fetchTripScheduleForServiceDay(payload.departureDate, payload.tripNumber).catch(() => null)
      : Promise.resolve(null),
    fetchActiveTrains().catch(() => null),
  ]);

  let snapshot: TripSnapshot = {
    departureDate: previous?.departureDate ?? payload.departureDate,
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
    fromPlatformConfirmed: previous?.fromPlatformConfirmed === true,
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

  if (trackRaw) {
    const stops = findTripStopDictionaries(trackRaw);
    scheduleAbsent = payload.tripNumber != null && stops.length === 0;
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
    snapshot.corridorStopCodes = corridorStopCodesFromStops(
      stops,
      payload.fromCode,
      payload.toCode,
      payload.departureDate
    );
  }

  const now = nowSwiftDate();
  const preDeparture = scheduledDeparture > now - 90;

  const nextMatch = findNextServiceTrip(nextRaw, payload);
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

    let delayMinutes: number | null = null;
    if (scheduledDate !== null && computedDate !== null) {
      delayMinutes = Math.round((computedDate - scheduledDate) / 60);
    }

    if (preDeparture) {
      if (delayMinutes !== null && delayMinutes > 0 && computedDate !== null) {
        nextDepartureDate = computedDate;
        snapshot.departureDate = computedDate;
        // Shift destination from *scheduled* arrival — never from a live-seeded payload.
        if (!hasComputedArrival) {
          const shift = computedDate - scheduledDeparture;
          snapshot.arrivalDate = scheduledArrival + Math.max(0, shift);
        }
        snapshot.statusLabel = DEPARTURE.delayed;
        snapshot.statusDetail = `+${delayMinutes}m`;
      } else {
        const status = (match.Status as string | undefined)?.trim() ?? "";
        if (status.toUpperCase() === "D") {
          snapshot.statusLabel = DEPARTURE.delayed;
          snapshot.statusDetail = null;
        } else if (["C", "B", "L", "E"].includes(status.toUpperCase())) {
          snapshot.statusLabel = mapStatusLetter(status);
          snapshot.statusDetail = null;
        } else {
          snapshot.statusLabel = DEPARTURE.onTime;
          snapshot.statusDetail = null;
        }
      }
      if (nextMatch.exactTripNumberMatch) {
        const platform = resolvedPlatformFromTrip(match);
        if (platform) {
          snapshot.fromPlatformText = preferredPlatformText(
            snapshot.fromPlatformText,
            platformLabel(platform)
          );
          if (tripPlatformIsActual(match)) snapshot.fromPlatformConfirmed = true;
        }
      }
    } else if (snapshot.statusLabel === DEPARTURE.delayed && nextMatch.trip) {
      const detail =
        delayMinutes !== null && delayMinutes > 0 ? `+${delayMinutes}m` : snapshot.statusDetail;
      snapshot.statusDetail = detail;
      snapshot.statusLabel = DEPARTURE.delayed;
    }
  }

  const trains = extractActiveTrains(glanceRaw);
  const train = matchActiveTrain(trains, payload);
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
    } else if (typeof train.DelaySeconds === "number" && train.DelaySeconds >= 60) {
      const minutes = Math.max(1, Math.round(train.DelaySeconds / 60));
      snapshot.arrivalDate = scheduledArrival + train.DelaySeconds;
      if (preDeparture) snapshot.departureDate = scheduledDeparture + train.DelaySeconds;
      snapshot.statusLabel = DEPARTURE.delayed;
      snapshot.statusDetail = `+${minutes}m`;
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
  //   • Post-departure with no live feed → tracking unavailable (original rule).
  //   • Also absent from the static Schedule/Trip timetable → "ghost train": flag it even
  //     before departure so a rider isn't shown a confident countdown for a train that may
  //     not be running. Absence from live feeds alone is normal ahead of departure, so we
  //     require a *clean* empty schedule (scheduleAbsent), never a fetch failure.
  if (train == null && nextMatch.trip == null) {
    const isCancelled = snapshot.statusLabel.toLowerCase().includes("cancel");
    if (!isCancelled && (scheduleAbsent || scheduledDeparture <= now)) {
      snapshot.statusLabel = DEPARTURE.trackingUnavailable;
      snapshot.statusDetail = null;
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
  const trips = extractNextServiceTrips(data);
  if (payload.tripNumber) {
    const exact = trips.find((trip) =>
      tripNumbersMatch(trip.TripNumber as string | undefined, payload.tripNumber)
    );
    if (exact) return { trip: exact, exactTripNumberMatch: true };
    if (payload.tripNumber.trim()) return { trip: null, exactTripNumberMatch: false };
  }

  const lineCode = (payload.lineCode ?? "").toUpperCase();
  const candidates = trips.filter((trip) => {
    const code = ((trip.LineCode as string | undefined) ?? "").toUpperCase();
    return !lineCode || code === lineCode;
  });

  let closest: Record<string, unknown> | null = null;
  let closestDelta = Number.POSITIVE_INFINITY;
  for (const trip of candidates) {
    const tripDate = dateFromTransitTime(
      (trip.ComputedDepartureTime as string | undefined) ??
        (trip.ScheduledDepartureTime as string | undefined) ??
        (trip.ScheduledTime as string | undefined),
      payload.departureDate
    );
    if (tripDate === null) continue;
    const delta = Math.abs(tripDate - payload.departureDate);
    if (delta < closestDelta) {
      closestDelta = delta;
      closest = trip;
    }
  }
  return { trip: closest, exactTripNumberMatch: false };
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
