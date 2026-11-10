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
}
export interface ObservedTrip {
  stationCode: string;
  tripNumber: string;
  startTime: string;
  serviceDay: string;
  samples: Array<{ at: string; delaySeconds: number }>;
}
const DAY = 86_400_000;
export const DELAY_THRESHOLD_SECONDS = 180;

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
    };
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
  const samples = new Map((previous?.samples ?? []).map(s => [s.at, s.delaySeconds]));
  samples.set(next.observedAt, Math.max(samples.get(next.observedAt) ?? 0, next.delaySeconds));
  const { stationCode, tripNumber, startTime, serviceDay } = next;
  return { stationCode, tripNumber, startTime, serviceDay,
    samples: [...samples].map(([at, delaySeconds]) => ({ at, delaySeconds })).sort((a, b) => a.at.localeCompare(b.at)),
  };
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
