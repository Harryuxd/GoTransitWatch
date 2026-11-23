/** Public train-feed observations, independent of riders, tokens and diagnostic reports. */
import { dateFromTransitTime, extractActiveTrains } from "./go-transit.js";
import { canonicalPassengerCode } from "./trip-updater.js";
import { decodeSwiftDate, encodeSwiftDate, torontoParts } from "./swift-date.js";

export interface Station { code: string; name: string; lat: number; lng: number; lines: string[] }
export interface StopObservation {
  stationCode: string;
  tripNumber: string;
  startTime: string;
  serviceDay: string;
  observedAt: string;
  delaySeconds: number;
  /** Early running is negative here; `delaySeconds` reads it as 0 and drives station figures. */
  signed?: number;
  cars?: number;
  lineCode?: string;
  originCode?: string;
  destinationCode?: string;
}
export interface ObservedTrip {
  stationCode: string;
  tripNumber: string;
  startTime: string;
  serviceDay: string;
  lineCode?: string;
  originCode?: string;
  destinationCode?: string;
  /** Readings per car count. */
  cars?: Record<string, number>;
  samples: Array<{ at: string; delaySeconds: number; signed?: number }>;
}
const DAY = 86_400_000;
export const DELAY_THRESHOLD_SECONDS = 180;
const LINE_CODES = new Set(["BR", "KI", "LE", "LW", "MI", "RH", "ST"]);

/** GO's feed names the Kitchener line GT; the app and site use KI. Unknown codes are dropped. */
export function normalizeLineCode(value: unknown): string | undefined {
  const code = typeof value === "string" ? value.trim().toUpperCase() : "";
  const line = code === "GT" ? "KI" : code;
  return LINE_CODES.has(line) ? line : undefined;
}

/** Service-day rollover is 04:00 Toronto; use civil arithmetic across DST. */
export function observationServiceDay(date: Date): string {
  const p = torontoParts(date);
  const civil = new Date(Date.UTC(p.year, p.month - 1, p.day - (p.hour < 4 ? 1 : 0)));
  return civil.toISOString().slice(0, 10);
}

/** Never infer station arrival from a clock, NextStop, or a moving train's stale At. */
export function extractStopObservations(feed: unknown, stations: Station[], now = new Date()): StopObservation[] {
  const known = new Set(stations.map(s => s.code));
  const observations = new Map<string, StopObservation>();
  for (const train of extractActiveTrains(feed)) {
    const raw = train as unknown as Record<string, unknown>;
    const stationCode = canonicalPassengerCode(String(raw.AtStationCode ?? ""));
    if (!known.has(stationCode) || raw.IsInMotion !== false) continue;
    const tripNumber = String(raw.TripNumber ?? "").trim();
    const startTime = typeof raw.StartTime === "string" ? raw.StartTime.trim() : "";
    if (!tripNumber || tripNumber.length > 32 || !/^\d{1,2}:\d{2}$/.test(startTime)) continue;
    if (typeof raw.DelaySeconds !== "number" || !Number.isFinite(raw.DelaySeconds) || Math.abs(raw.DelaySeconds) > DAY / 1000) continue;
    const modified = typeof raw.ModifiedDate === "string" ? raw.ModifiedDate : "";
    // Full local timestamp required: a bare clock has no reliable source day.
    if (!/^\d{4}-\d{2}-\d{2}[ T]\d{2}:\d{2}:\d{2}$/.test(modified)) continue;
    const parsed = dateFromTransitTime(modified, encodeSwiftDate(now));
    if (parsed == null) continue;
    const observed = decodeSwiftDate(parsed);
    const age = now.getTime() - observed.getTime();
    if (age > 180_000 || age < -60_000) continue;
    const observation: StopObservation = {
      stationCode, tripNumber, startTime, serviceDay: observationServiceDay(observed),
      observedAt: observed.toISOString(), delaySeconds: Math.max(0, Math.round(raw.DelaySeconds)),
      signed: Math.round(raw.DelaySeconds),
    };
    const cars = Number(raw.Cars);
    if (Number.isInteger(cars) && cars > 0 && cars <= 24) observation.cars = cars;
    const lineCode = normalizeLineCode(raw.LineCode);
    if (lineCode) observation.lineCode = lineCode;
    const originCode = canonicalPassengerCode(String(raw.FirstStopCode ?? ""));
    const destinationCode = canonicalPassengerCode(String(raw.LastStopCode ?? ""));
    if (known.has(originCode)) observation.originCode = originCode;
    if (known.has(destinationCode)) observation.destinationCode = destinationCode;
    const key = observationKey(observation);
    const previous = observations.get(key);
    if (!previous || previous.observedAt < observation.observedAt) observations.set(key, observation);
  }
  return [...observations.values()];
}

export function observationKey(value: Pick<StopObservation, "stationCode" | "tripNumber" | "startTime" | "serviceDay">): string {
  return [value.stationCode, value.serviceDay, value.tripNumber, value.startTime].join("|");
}

export function mergeObservation(previous: ObservedTrip | null, next: StopObservation): ObservedTrip {
  const samples = new Map((previous?.samples ?? []).map(s => [s.at, s]));
  const same = samples.get(next.observedAt);
  // Keep the pair together: the reading with the larger delay wins.
  if (!same || next.delaySeconds > same.delaySeconds || same.signed == null) {
    samples.set(next.observedAt, { at: next.observedAt, delaySeconds: Math.max(same?.delaySeconds ?? 0, next.delaySeconds),
      ...(next.signed != null ? { signed: next.signed } : {}) });
  }
  // A repeated source reading is not another observation of the train's length.
  const cars = next.cars && !same ? { ...previous?.cars, [next.cars]: (previous?.cars?.[next.cars] ?? 0) + 1 } : previous?.cars;
  const { stationCode, tripNumber, startTime, serviceDay } = next;
  const lineCode = next.lineCode ?? previous?.lineCode;
  const originCode = next.originCode ?? previous?.originCode;
  const destinationCode = next.destinationCode ?? previous?.destinationCode;
  return { stationCode, tripNumber, startTime, serviceDay, ...(lineCode ? { lineCode } : {}),
    ...(originCode ? { originCode } : {}), ...(destinationCode ? { destinationCode } : {}),
    ...(cars ? { cars } : {}),
    samples: [...samples.values()].sort((a, b) => a.at.localeCompare(b.at)),
  };
}

export interface RollupTotals { trips: number; delayed: number; totalDelaySeconds: number; maxDelaySeconds: number }
export interface DailyRollup {
  version: 1;
  day: string;
  generatedAt: string;
  /** Each trip observed at a station counts once, using its highest sampled delay there. */
  stations: Record<string, RollupTotals>;
  /** Each trip counts once per line, using its highest delay at any observed station. */
  lines: Record<string, RollupTotals>;
  trips: Record<string, { startTime: string; lineCode?: string; stationsObserved: number; maxDelaySeconds: number }>;
  /** GO's published timetable for the day; absent when it could not be fetched. */
  scheduled?: Record<string, { trips: number; lines: Record<string, number> }>;
}

function addTotal(totals: Record<string, RollupTotals>, key: string, delaySeconds: number) {
  const row = totals[key] ??= { trips: 0, delayed: 0, totalDelaySeconds: 0, maxDelaySeconds: 0 };
  row.trips += 1;
  if (delaySeconds >= DELAY_THRESHOLD_SECONDS) row.delayed += 1;
  row.totalDelaySeconds += delaySeconds;
  row.maxDelaySeconds = Math.max(row.maxDelaySeconds, delaySeconds);
}

/** Compact, permanent summary of one completed service day; raw per-sample records expire separately. */
export function summarizeServiceDay(records: ObservedTrip[], day: string, now = new Date(),
  schedule?: { stations: Record<string, { times: number[]; lines: Record<string, number> }> } | null): DailyRollup {
  const stations: Record<string, RollupTotals> = {};
  const trips = new Map<string, { tripNumber: string; startTime: string; lineCode?: string; stations: Set<string>; maxDelaySeconds: number }>();
  for (const record of records) {
    if (record.serviceDay !== day || !record.samples.length) continue;
    const delaySeconds = Math.max(...record.samples.map(sample => sample.delaySeconds));
    addTotal(stations, record.stationCode, delaySeconds);
    const key = `${record.tripNumber}|${record.startTime}`;
    const trip = trips.get(key) ?? { tripNumber: record.tripNumber, startTime: record.startTime, stations: new Set<string>(), maxDelaySeconds: 0 };
    trip.stations.add(record.stationCode);
    trip.maxDelaySeconds = Math.max(trip.maxDelaySeconds, delaySeconds);
    trip.lineCode ??= record.lineCode;
    trips.set(key, trip);
  }
  const lines: Record<string, RollupTotals> = {};
  const tripSummaries: DailyRollup["trips"] = {};
  for (const trip of trips.values()) {
    if (trip.lineCode) addTotal(lines, trip.lineCode, trip.maxDelaySeconds);
    const summary = { startTime: trip.startTime, ...(trip.lineCode ? { lineCode: trip.lineCode } : {}),
      stationsObserved: trip.stations.size, maxDelaySeconds: trip.maxDelaySeconds };
    const existing = tripSummaries[trip.tripNumber];
    // Trip numbers are unique within a service day in practice; keep the worse record if one repeats.
    if (!existing || existing.maxDelaySeconds < summary.maxDelaySeconds) tripSummaries[trip.tripNumber] = summary;
  }
  const rollup: DailyRollup = { version: 1, day, generatedAt: now.toISOString(), stations, lines, trips: tripSummaries };
  if (schedule) rollup.scheduled = Object.fromEntries(Object.entries(schedule.stations)
    .map(([code, row]) => [code, { trips: row.times.length, lines: row.lines }]));
  return rollup;
}

export function stationHistory(records: ObservedTrip[], code: string, now = new Date()) {
  const cutoff = now.getTime() - 7 * DAY;
  const trips = records.filter(r => r.stationCode === code).flatMap(record => {
    const samples = record.samples.filter(s => Date.parse(s.at) >= cutoff && Date.parse(s.at) <= now.getTime());
    return samples.length ? [Math.max(...samples.map(s => s.delaySeconds))] : [];
  });
  return { observedTrips: trips.length, delayedTrips: trips.filter(s => s >= DELAY_THRESHOLD_SECONDS).length,
    averageDelayMinutes: trips.length ? Math.round(trips.reduce((sum, s) => sum + s, 0) / trips.length / 60 * 10) / 10 : null,
    days: 7 as const };
}

export interface DailyStationHistory {
  day: string;
  observedTrips: number;
  delayedTrips: number;
  averageDelayMinutes: number | null;
}

/** Seven GO service days, oldest first; unknown days remain null rather than on time. */
export function stationHistoryDaily(records: ObservedTrip[], code: string, now = new Date()): DailyStationHistory[] {
  const currentDay = observationServiceDay(now);
  // These are civil calendar labels, not 24-hour offsets from a Toronto instant.
  // A service day crossing a DST transition may contain 23 or 25 hours.
  const civilDay = Date.parse(`${currentDay}T12:00:00Z`);
  const days = Array.from({ length: 7 }, (_, index) =>
    new Date(civilDay - (6 - index) * DAY).toISOString().slice(0, 10));
  const daySet = new Set(days);
  const cutoff = now.getTime() - 7 * DAY;
  const tripMaxima = new Map<string, { day: string; delaySeconds: number }>();
  for (const record of records) {
    if (record.stationCode !== code || !daySet.has(record.serviceDay)) continue;
    const samples = record.samples.filter(sample => {
      const at = Date.parse(sample.at);
      return at >= cutoff && at <= now.getTime();
    });
    if (!samples.length) continue;
    const key = observationKey(record);
    const maximum = Math.max(...samples.map(sample => sample.delaySeconds));
    tripMaxima.set(key, { day: record.serviceDay,
      delaySeconds: Math.max(tripMaxima.get(key)?.delaySeconds ?? 0, maximum) });
  }
  return days.map(day => {
    const delays = [...tripMaxima.values()].filter(trip => trip.day === day).map(trip => trip.delaySeconds);
    return { day, observedTrips: delays.length,
      delayedTrips: delays.filter(delay => delay >= DELAY_THRESHOLD_SECONDS).length,
      averageDelayMinutes: delays.length ? Math.round(delays.reduce((sum, delay) => sum + delay, 0) / delays.length / 60 * 10) / 10 : null };
  });
}

export function stationLive(observations: StopObservation[], code: string, now = new Date()) {
  const rows = observations.filter(o => o.stationCode === code && now.getTime() - Date.parse(o.observedAt) <= 180_000);
  return { trains: rows.length, delayed: rows.filter(o => o.delaySeconds >= DELAY_THRESHOLD_SECONDS).length,
    maxDelayMinutes: rows.length ? Math.round(Math.max(...rows.map(o => o.delaySeconds)) / 60) : null,
    updatedAt: rows.length ? rows.map(o => o.observedAt).sort().at(-1)! : null };
}
