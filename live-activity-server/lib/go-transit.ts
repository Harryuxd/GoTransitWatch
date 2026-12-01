import { cacheGet, cacheSet } from "./session-store.js";
import {
  decodeSwiftDate,
  formatTorontoScheduleDay,
  torontoCivilToSwift,
  torontoParts,
} from "./swift-date.js";

/**
 * Metrolinx Open Data fetch helpers for the ActivityKit push updater.
 */

const BASE_URL =
  process.env.METROLINX_BASE_URL?.trim() ||
  "https://api.openmetrolinx.com/OpenDataAPI/api/V1";
async function metrolinxFetch(path: string): Promise<unknown> {
  const apiKey = process.env.METROLINX_API_KEY?.trim();
  if (!apiKey) throw new Error("METROLINX_API_KEY is not configured");
  const url = new URL(BASE_URL + path);
  url.searchParams.set("key", apiKey);
  const response = await fetch(url.toString(), {
    headers: { Accept: "application/json" },
    signal: AbortSignal.timeout(15_000),
  });
  if (!response.ok) {
    throw new Error(`Metrolinx ${path} HTTP ${response.status}`);
  }
  return response.json();
}

export async function fetchNextService(stopCode: string): Promise<unknown> {
  return metrolinxFetch(`/Stop/NextService/${encodeURIComponent(stopCode)}`);
}

export async function fetchAllLines(date: string): Promise<unknown> {
  return metrolinxFetch(`/Schedule/Line/All/${encodeURIComponent(date)}`);
}

export async function fetchLineSchedule(date: string, lineCode: string, direction: string): Promise<unknown> {
  return metrolinxFetch(`/Schedule/Line/${encodeURIComponent(date)}/${encodeURIComponent(lineCode)}/${encodeURIComponent(direction)}`);
}

export async function fetchTripSchedule(date: string, tripNumber: string): Promise<unknown> {
  return metrolinxFetch(
    `/Schedule/Trip/${encodeURIComponent(date)}/${encodeURIComponent(tripNumber)}`
  );
}

/** In-process timetable cache (covers +15s/+30s/+45s follow-ups in the same isolate). */
const tripScheduleMemory = new Map<string, { at: number; data: unknown }>();
const TRIP_SCHEDULE_TTL_MS = 2 * 60 * 1000;

/**
 * Schedule/Trip for a Live Activity session — memory first, then Redis, then Metrolinx.
 * Glance / NextService stay uncached so motion stays live.
 */
export async function fetchTripScheduleCached(date: string, tripNumber: string): Promise<unknown> {
  const key = `${date}:${tripNumber}`;
  const mem = tripScheduleMemory.get(key);
  if (mem && Date.now() - mem.at < TRIP_SCHEDULE_TTL_MS) {
    return mem.data;
  }

  const redisKey = `live-activity:trip-schedule:${key}`;
  const cached = await cacheGet(redisKey);
  if (cached) {
    tripScheduleMemory.set(key, { at: Date.now(), data: cached });
    return cached;
  }

  const fresh = await fetchTripSchedule(date, tripNumber);
  tripScheduleMemory.set(key, { at: Date.now(), data: fresh });
  if (fresh) {
    await cacheSet(redisKey, fresh, 120);
  }
  return fresh;
}

/**
 * Schedule/Trip for the trip's GO service day. Metrolinx files after-midnight runs under
 * the previous day (trip 1041 leaves Union "24:17" on 20261018, and 20261019 has no such
 * trip), so an early-morning departure that comes back empty is retried a day earlier.
 * Returns null when no stops were found and any attempt failed (transient, not absent).
 */
export async function fetchTripScheduleForServiceDay(
  departureSwift: number,
  tripNumber: string,
  fetcher: (date: string, tripNumber: string) => Promise<unknown> = fetchTripScheduleCached
): Promise<unknown | null> {
  const days = [formatScheduleDay(departureSwift)];
  if (torontoParts(decodeSwiftDate(departureSwift)).hour < 4) {
    days.push(formatScheduleDay(departureSwift - 86400));
  }

  let empty: unknown = null;
  let failed = false;
  for (const day of days) {
    try {
      const data = await fetcher(day, tripNumber);
      if (findTripStopDictionaries(data).length > 0) return data;
      empty = data;
    } catch {
      failed = true;
    }
  }
  return failed ? null : empty;
}

/**
 * Shifts a parsed clock by whole days so it lands near the trip it describes. A "24:17"
 * read against an after-midnight reference, or a service-day date stamped on an
 * after-midnight time, would otherwise sit a full day off. Departures land within
 * [anchor − 12h, anchor + 12h); arrivals within [anchor − 6h, anchor + 18h).
 */
export function snapToTripDay(value: number | null, anchorSwift: number, isArrival = false): number | null {
  if (value === null) return null;
  const lower = anchorSwift - (isArrival ? 6 : 12) * 3600;
  const days = Math.floor((value - lower) / 86400);
  return value - days * 86400;
}

export async function fetchActiveTrains(): Promise<unknown> {
  return metrolinxFetch("/ServiceataGlance/Trains/All");
}

export async function fetchUPTripUpdates(): Promise<unknown> {
  return metrolinxFetch("/UP/Gtfs/Feed/TripUpdates");
}

export async function fetchUPVehiclePositions(): Promise<unknown> {
  return metrolinxFetch("/UP/Gtfs/Feed/VehiclePosition");
}

export function stringValue(keys: string[], dict: Record<string, unknown>): string | null {
  for (const key of keys) {
    const value = dict[key];
    if (typeof value === "string" && value.length > 0) return value;
    if (typeof value === "number") return String(value);
  }
  return null;
}

export function findTripStopDictionaries(object: unknown): Array<Record<string, unknown>> {
  if (Array.isArray(object)) {
    return object.flatMap((item) => findTripStopDictionaries(item));
  }
  if (!object || typeof object !== "object") return [];
  const dict = object as Record<string, unknown>;

  if (Array.isArray(dict.Trips)) {
    return dict.Trips.flatMap((trip) => findTripStopDictionaries(trip));
  }
  if (dict.Trips && typeof dict.Trips === "object" && !Array.isArray(dict.Trips)) {
    return findTripStopDictionaries(dict.Trips);
  }
  if (Array.isArray(dict.Stops)) return dict.Stops as Array<Record<string, unknown>>;
  if (dict.Stops && typeof dict.Stops === "object") {
    const stops = dict.Stops as Record<string, unknown>;
    if (Array.isArray(stops.Stop)) return stops.Stop as Array<Record<string, unknown>>;
  }
  if (Array.isArray(dict.Stop)) return dict.Stop as Array<Record<string, unknown>>;
  return [];
}

export function normalizedPlatform(value: string | null | undefined): string | null {
  if (!value) return null;
  const trimmed = value.trim();
  if (!trimmed) return null;
  if (/^\d{4}$/.test(trimmed)) return null;
  return trimmed;
}

export function platformLabel(raw: string | null | undefined): string | null {
  if (!raw) return null;
  const trimmed = raw.trim();
  if (!trimmed) return null;
  const lower = trimmed.toLowerCase();
  if (
    lower.startsWith("platform") ||
    lower.startsWith("scheduled") ||
    lower.startsWith("predicted")
  ) {
    return trimmed;
  }
  return `Platform ${trimmed}`;
}

export function trackPlatformLabel(stop: Record<string, unknown>): string | null {
  const track = (stop.Track as Record<string, unknown> | undefined) ?? {};
  const actual = normalizedPlatform(stringValue(["Actual"], track));
  const scheduled = normalizedPlatform(stringValue(["Scheduled"], track));
  if (actual && scheduled && actual !== scheduled) {
    return platformLabel(`${actual} · was ${scheduled}`);
  }
  return platformLabel(actual ?? scheduled);
}

/** True when the stop's track is GO-assigned (Track.Actual), not only scheduled. */
export function trackPlatformIsActual(stop: Record<string, unknown>): boolean {
  const track = (stop.Track as Record<string, unknown> | undefined) ?? {};
  return normalizedPlatform(stringValue(["Actual"], track)) !== null;
}

/** True when a NextService trip reports an ActualPlatform, not only ScheduledPlatform. */
export function tripPlatformIsActual(trip: Record<string, unknown>): boolean {
  return normalizedPlatform(stringValue(["ActualPlatform"], trip)) !== null;
}

export function normalizeTripNumber(value: string): string {
  const trimmed = value.trim();
  const stripped = trimmed.replace(/^0+/, "");
  return stripped.length === 0 ? "0" : stripped;
}

export function tripNumbersMatch(lhs: string | null | undefined, rhs: string | null | undefined): boolean {
  if (!lhs || !rhs) return false;
  const a = lhs.trim();
  const b = rhs.trim();
  if (!a || !b) return false;
  if (a.toLowerCase() === b.toLowerCase()) return true;
  return normalizeTripNumber(a).toLowerCase() === normalizeTripNumber(b).toLowerCase();
}

/**
 * Parses Metrolinx clock / datetime strings as America/Toronto local time
 * into Swift AbsoluteTime seconds (same epoch iOS ContentState uses).
 */
export function dateFromTransitTime(raw: string | null | undefined, referenceSwift: number): number | null {
  if (!raw) return null;

  // Full Metrolinx timestamps from Schedule/Trip (e.g. "2026-08-27 10:19:00") — local, not UTC.
  const fullMatch = raw.match(/^(\d{4})-(\d{2})-(\d{2})[ T](\d{1,2}):(\d{2})(?::(\d{2}))?/);
  if (fullMatch) {
    return torontoCivilToSwift({
      year: Number(fullMatch[1]),
      month: Number(fullMatch[2]),
      day: Number(fullMatch[3]),
      hour: Number(fullMatch[4]),
      minute: Number(fullMatch[5]),
      second: fullMatch[6] ? Number(fullMatch[6]) : 0,
    });
  }

  const match = raw.match(/^(\d{1,2}):(\d{2})(?::(\d{2}))?$/);
  if (!match) return null;

  const refParts = torontoParts(decodeSwiftDate(referenceSwift));
  return torontoCivilToSwift({
    year: refParts.year,
    month: refParts.month,
    day: refParts.day,
    hour: Number(match[1]),
    minute: Number(match[2]),
    second: match[3] ? Number(match[3]) : 0,
  });
}

/** Origin row — departure clock only. */
export function tripOriginDepartureTimes(
  stop: Record<string, unknown>,
  referenceSwift: number
): { scheduled: number | null; computed: number | null } {
  const departureContainer = (stop.DepartureTime as Record<string, unknown> | undefined) ?? {};
  const scheduledRaw =
    stringValue(["Scheduled"], departureContainer) ??
    stringValue(["ScheduledTime", "sortingTime", "SortingTime", "Time"], stop);
  const computedRaw =
    stringValue(["Computed"], departureContainer) ??
    stringValue(["ComputedTime", "EstimatedTime", "ActualTime"], stop);
  return {
    scheduled: dateFromTransitTime(scheduledRaw, referenceSwift),
    computed: dateFromTransitTime(computedRaw, referenceSwift),
  };
}

/** Destination row — arrival clock first; terminals may only publish DepartureTime. */
export function tripDestinationArrivalTimes(
  stop: Record<string, unknown>,
  referenceSwift: number
): { scheduled: number | null; computed: number | null } {
  const departureContainer = (stop.DepartureTime as Record<string, unknown> | undefined) ?? {};
  const arrivalContainer = (stop.ArrivalTime as Record<string, unknown> | undefined) ?? {};
  const scheduledRaw =
    stringValue(["Scheduled"], arrivalContainer) ??
    stringValue(["Scheduled"], departureContainer) ??
    stringValue(["ScheduledTime", "sortingTime", "SortingTime", "Time"], stop);
  const computedRaw =
    stringValue(["Computed"], arrivalContainer) ??
    stringValue(["Computed"], departureContainer) ??
    stringValue(["ComputedTime", "EstimatedTime", "ActualTime"], stop);
  const arrival = (raw: string | null): number | null => {
    const parsed = dateFromTransitTime(raw, referenceSwift);
    if (parsed !== null && parsed <= referenceSwift) {
      const followingDay = parsed + 86400;
      if (followingDay > referenceSwift && followingDay - referenceSwift <= 6 * 3600) return followingDay;
    }
    return parsed;
  };
  return {
    scheduled: arrival(scheduledRaw),
    computed: arrival(computedRaw),
  };
}

/** @deprecated Prefer origin/destination-specific readers above. */
export function tripStopTimes(
  stop: Record<string, unknown>,
  referenceSwift: number
): { scheduled: number | null; computed: number | null } {
  return tripOriginDepartureTimes(stop, referenceSwift);
}

/** yyyyMMdd for Schedule/Trip — Toronto service day of the payload clock. */
export function formatScheduleDay(referenceSwift: number): string {
  return formatTorontoScheduleDay(referenceSwift);
}

/**
 * Keep shared platforms ("5 & 6") when a refresh only returns one of those numbers
 * (trip 3625). A platform outside the pair is still a real reassignment.
 */
export function preferredPlatformText(existing: string | null, incoming: string | null): string | null {
  const incomingTrimmed = incoming?.trim();
  if (!incomingTrimmed) return existing;
  const incomingLabel = platformLabel(incomingTrimmed) ?? incomingTrimmed;
  if (!existing?.trim()) return incomingLabel;
  const existingTokens = platformNumberTokens(existing);
  const incomingTokens = platformNumberTokens(incomingLabel);
  // The app marks a platform it guessed ("9 · Likely") or took from the timetable
  // ("9 · Scheduled"). A surer reading of the same platform replaces it and drops the marker.
  const surer = platformCertainty(incomingLabel) > platformCertainty(existing);
  if (existingTokens.length >= 2 && incomingTokens.length === 1 && existingTokens.includes(incomingTokens[0])) {
    return existing;
  }
  // Same platforms in another spelling ("Platform 7 & 8" vs Union board "7/8").
  if (existingTokens.length > 0 && samePlatforms(existing, incomingLabel)) return surer ? incomingLabel : existing;
  return incomingLabel;
}

/** 0 guessed, 1 timetable, 2 unmarked. */
function platformCertainty(label: string): number {
  return /likely|predicted/i.test(label) ? 0 : /scheduled/i.test(label) ? 1 : 2;
}

/** True when two labels name the same platforms, however GO spelled them (trip 9626). */
export function samePlatforms(a: string, b: string): boolean {
  const left = new Set(platformNumberTokens(a));
  const right = new Set(platformNumberTokens(b));
  if (left.size === 0) return a.trim() === b.trim();
  return left.size === right.size && [...left].every((token) => right.has(token));
}

function platformNumberTokens(raw: string): string[] {
  return raw
    .replace(/scheduled platform /gi, "")
    .replace(/predicted platform /gi, "")
    .replace(/ · scheduled/gi, "")
    .replace(/ · likely/gi, "")
    // "Platform 9 · was 04" is platform 9; reading it as "9WAS04" let it replace Union's
    // "9 & 10" at departure and re-alert "Platform 9" (3205, Nov 18).
    .replace(/\s*·\s*was\b.*$/i, "")
    .replace(/platform /gi, "")
    .replace(/plat /gi, "")
    .replace(/ and /gi, "&")
    .replace(/[/,]/g, "&")
    .split("&")
    .map((fragment) => fragment.trim().toUpperCase().replace(/[^0-9A-Z]/g, ""))
    .map((token) => (token.startsWith("P") ? token.slice(1) : token))
    .filter((token) => token.length > 0 && /\d/.test(token));
}

/** Assigned Union platform per normalized trip number from the departures board. */
export function unionBoardPlatforms(data: unknown): Map<string, string> {
  const result = new Map<string, string>();
  const root = data as { AllDepartures?: { Trip?: unknown } } | null;
  const trips = root?.AllDepartures?.Trip;
  if (!Array.isArray(trips)) return result;
  for (const raw of trips as Array<Record<string, unknown>>) {
    const trip = String(raw.TripNumber ?? "").trim().replace(/^0+(?=.)/, "");
    const platform = String(raw.Platform ?? "").trim();
    if (!trip || !platform || platform === "-") continue;
    result.set(trip.toUpperCase(), platform);
  }
  return result;
}

export async function fetchUnionDepartures(): Promise<unknown> {
  return metrolinxFetch("/ServiceUpdate/UnionDepartures/All");
}

const TRACK_SEGMENTS = new Set([
  "SCOT", "KING", "HBCH", "CNDA", "BATH", "BATHE", "STWE", "PAWE", "CHEV", "SNDS", "HALS", "DON"
]);

export function canonicalPassengerCode(raw: string): string {
  const code = raw.trim().toUpperCase();
  if (!code || TRACK_SEGMENTS.has(code)) return "";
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

export function stopCodesMatch(lhs: string | null | undefined, rhs: string): boolean {
  if (!lhs) return false;
  const a = canonicalPassengerCode(lhs);
  const b = canonicalPassengerCode(rhs);
  if (!a || !b) return false;
  return a === b;
}

export interface ActiveTrainRecord {
  TripNumber?: string;
  LineCode?: string;
  OriginCode?: string;
  DestinationCode?: string;
  FirstStopCode?: string;
  LastStopCode?: string;
  IsInMotion?: boolean;
  AtStationCode?: string;
  PrevStopCode?: string;
  NextStopCode?: string;
  DelaySeconds?: number;
  Status?: string;
  Latitude?: number;
  Longitude?: number;
  ModifiedDate?: string;
}

export function extractActiveTrains(data: unknown): ActiveTrainRecord[] {
  const root = data as Record<string, unknown>;
  const glance = root.ServiceataGlance as Record<string, unknown> | undefined;
  if (Array.isArray(glance?.Trains)) return glance!.Trains as ActiveTrainRecord[];
  const trips = root.Trips as Record<string, unknown> | undefined;
  if (Array.isArray(trips?.Trip)) return trips!.Trip as ActiveTrainRecord[];
  return [];
}

/** GO trains don't run this early away from their first stop (staged early at the origin is normal). */
export const MAX_EARLY_AWAY_FROM_ORIGIN_SECONDS = 15 * 60;
/** A moving train that hasn't reported for this long is no longer where it says. */
export const MAX_SILENCE_WHILE_MOVING_SECONDS = 10 * 60;

/**
 * ServiceataGlance can keep a row for a train that isn't running: cancelled trip 3230
 * (2026-11-27) sat "at Bloor, moving", 58 min early, ModifiedDate frozen 23 min before it was
 * due to leave Bramalea. Mirrors the app's `LiveTrainPlausibility.isUsable`.
 */
export function liveTrainUsable(train: ActiveTrainRecord, nowSwift: number): boolean {
  const atFirstStop = !!train.FirstStopCode?.trim() && !!train.AtStationCode?.trim()
    && stopCodesMatch(train.AtStationCode, train.FirstStopCode!);
  if (typeof train.DelaySeconds === "number" && train.DelaySeconds <= -MAX_EARLY_AWAY_FROM_ORIGIN_SECONDS && !atFirstStop) {
    return false;
  }
  const modified = typeof train.ModifiedDate === "string" ? train.ModifiedDate.trim() : "";
  if (train.IsInMotion === true && /^\d{4}-\d{2}-\d{2}[ T]\d{2}:\d{2}:\d{2}$/.test(modified)) {
    const at = dateFromTransitTime(modified, nowSwift);
    if (at != null && nowSwift - at > MAX_SILENCE_WHILE_MOVING_SECONDS) return false;
  }
  return true;
}

/** Schedule/Trip marks a cancelled run `Status: "C"` with no stops (trip 3230, 2026-11-27). */
export function tripScheduleCancelled(data: unknown): boolean {
  const trips = (data as Record<string, unknown> | null | undefined)?.Trips;
  const list: unknown[] = Array.isArray(trips)
    ? trips
    : Array.isArray((trips as Record<string, unknown> | undefined)?.Trip)
      ? (trips as Record<string, unknown>).Trip as unknown[]
      : [];
  return list.some((trip) =>
    String((trip as Record<string, unknown> | null)?.Status ?? "").trim().toUpperCase() === "C");
}

export function matchActiveTrain(
  trains: ActiveTrainRecord[],
  payload: { tripNumber: string | null; lineCode: string | null; fromCode: string; toCode: string }
): ActiveTrainRecord | null {
  const tripNumber = payload.tripNumber?.trim();
  if (tripNumber) {
    return trains.find((train) => tripNumbersMatch(train.TripNumber, tripNumber)) ?? null;
  }
  const lineCode = (payload.lineCode ?? "").toUpperCase();
  const from = payload.fromCode.toUpperCase();
  const to = payload.toCode.toUpperCase();
  return (
    trains.find((train) => {
      const lineOK = (train.LineCode ?? "").toUpperCase() === lineCode;
      if (!lineOK) return false;
      const origin = (train.OriginCode ?? train.FirstStopCode ?? "").toUpperCase();
      const dest = (train.DestinationCode ?? train.LastStopCode ?? "").toUpperCase();
      return origin.includes(from) || dest.includes(to) || origin === from || dest === to;
    }) ?? null
  );
}

/**
 * Trip rows from Stop/NextService. GO currently publishes flat `Lines` rows (one per trip,
 * StopCode on the row); older payloads nest `Trips.Trip` under each line with StopCode on
 * the envelope. With `stopCode`, rows naming another stop, or that nothing identifies, are dropped.
 */
export function extractNextServiceTrips(data: unknown, stopCode?: string): Array<Record<string, unknown>> {
  const nextService = (data as { NextService?: Record<string, unknown> } | null)?.NextService;
  const lines = Array.isArray(nextService?.Lines) ? (nextService!.Lines as unknown[]) : [];
  const envelopeStop = typeof nextService?.StopCode === "string" ? nextService.StopCode : "";
  const trips: Array<Record<string, unknown>> = [];
  const seen = new Set<string>();
  for (const raw of lines) {
    if (!raw || typeof raw !== "object") continue;
    const line = raw as Record<string, unknown>;
    const rowStop = typeof line.StopCode === "string" ? line.StopCode.trim() : "";
    if (stopCode !== undefined && !nextServiceStopMatches(rowStop || envelopeStop, stopCode)) continue;
    const nested = (line.Trips as Record<string, unknown> | undefined)?.Trip ?? line.Trip;
    const rows = Array.isArray(nested) ? (nested as unknown[]) : "TripNumber" in line ? [line] : [];
    for (const row of rows) {
      if (!row || typeof row !== "object") continue;
      const trip = row as Record<string, unknown>;
      const key = `${String(trip.TripNumber ?? "").trim()}|${String(trip.ScheduledDepartureTime ?? trip.ScheduledTime ?? "")}`;
      if (seen.has(key)) continue;
      seen.add(key);
      trips.push(trip.LineCode == null && line.LineCode != null ? { ...trip, LineCode: line.LineCode } : trip);
    }
  }
  return trips;
}

/** Bus stop numbers can drop leading zeros between feeds ("00221" vs "221"). */
function nextServiceStopMatches(rowStop: string, stopCode: string): boolean {
  const a = rowStop.trim().toUpperCase();
  const b = stopCode.trim().toUpperCase();
  if (!a || !b) return false;
  if (/^\d+$/.test(a) && /^\d+$/.test(b)) return Number(a) === Number(b);
  return stopCodesMatch(a, b);
}

export function resolvedPlatformFromTrip(trip: Record<string, unknown>): string | null {
  const platform =
    stringValue(["Platform", "Track", "ActualPlatform"], trip) ??
    stringValue(["ScheduledPlatform"], trip);
  return normalizedPlatform(platform);
}

/** The alert poller, station collector and QA tick all read these feeds in the same minute. */
const ALERT_FEEDS_SHARE_MS = 30_000;
let sharedAlertFeeds: { at: number; task: Promise<unknown[]> } | null = null;

export async function fetchFavouriteAlertFeeds(): Promise<unknown[]> {
  const now = Date.now();
  if (sharedAlertFeeds && now - sharedAlertFeeds.at < ALERT_FEEDS_SHARE_MS) return sharedAlertFeeds.task;
  // Both feeds must succeed before making delivery decisions.
  const task = Promise.all([
    metrolinxFetch("/ServiceUpdate/ServiceAlert/All"),
    metrolinxFetch("/ServiceUpdate/InformationAlert/All"),
  ]);
  const entry = { at: now, task };
  sharedAlertFeeds = entry;
  // A failed fetch is not shared, so the next caller retries.
  task.catch(() => { if (sharedAlertFeeds === entry) sharedAlertFeeds = null; });
  return task;
}
