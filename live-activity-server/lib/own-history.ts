/** Aggregates our own saved days into the history response shape. Never mixed with the publisher's data. */
import { Redis } from "@upstash/redis";
import catalog from "../fixtures/station-catalog.json" with { type: "json" };
import { normalizeTripNumber } from "./go-transit.js";
import { observationServiceDay } from "./station-observations.js";
import { trainHistoryKey, type TrainDay, type TrainHistoryDay } from "./train-history.js";

export const OWN_HISTORY_SOURCE = "metrolinx-observations";
export const MIN_USABLE_DAYS = 5;
const WINDOW_DAYS = 30;
const DAY_MS = 86_400_000;
const CACHE_KEY = "train-history:v1:aggregate";
const CACHE_SECONDS = 6 * 3600;
/** A holiday counts as a weekend day only when this share of its trains run on weekends. */
const WEEKEND_MATCH = 0.8;
const STATION_NAMES = new Map((catalog as Array<{ code: string; name: string }>).map(s => [s.code, s.name]));

/** Early and cancelled counts are unknown, so they are absent rather than zero. */
export interface OwnMetrics {
  timedTrips: number; withinFiveMinutes: number; averageDelayMinutes: number | null; onTimeCount: number;
  late5To15Count: number; late15To30Count: number; late30PlusCount: number; averageOfLateMinutes: number | null;
}
export interface OwnTrip extends OwnMetrics {
  lineCode: string; tripNumber: string; variant: string; schedule: string; start: string; end: null;
  origin: string; destination: string; from: string; to: string;
  platform: { mostUsed: string; observations: number; total: number } | null;
}
export interface OwnHistory {
  version: 1; source: typeof OWN_HISTORY_SOURCE; importedAt: string; performanceUpdatedAt: string;
  from: string; to: string; days: number; trips: OwnTrip[]; lines: Array<OwnMetrics & { lineCode: string }>;
}
export type OwnHistoryStore = Pick<Redis, "get" | "set" | "mget">;

const iso = (date: Date) => date.toISOString().slice(0, 10);
const weekday = (day: string) => new Date(`${day}T12:00:00Z`).getUTCDay();

/** Ontario holidays on which GO may run another timetable (statutory days, Civic Holiday, Boxing Day). */
export function isOntarioHoliday(day: string): boolean {
  const year = Number(day.slice(0, 4));
  const nth = (month: number, dow: number, n: number) => {
    const first = new Date(Date.UTC(year, month - 1, 1)).getUTCDay();
    return iso(new Date(Date.UTC(year, month - 1, 1 + (dow - first + 7) % 7 + (n - 1) * 7)));
  };
  // Anonymous Gregorian computus.
  const a = year % 19, b = Math.floor(year / 100), c = year % 100, d = Math.floor(b / 4), e = b % 4, f = Math.floor((b + 8) / 25);
  const g = Math.floor((b - f + 1) / 3), h = (19 * a + b - d - g + 15) % 30, i = Math.floor(c / 4), k = c % 4;
  const l = (32 + 2 * e + 2 * i - h - k) % 7, m = Math.floor((a + 11 * h + 22 * l) / 451), n = h + l - 7 * m + 114;
  const goodFriday = iso(new Date(Date.UTC(year, Math.floor(n / 31) - 1, n % 31 + 1) - 2 * DAY_MS));
  const may24 = new Date(Date.UTC(year, 4, 24));
  const victoria = iso(new Date(may24.getTime() - ((may24.getUTCDay() + 6) % 7) * DAY_MS));
  return [`${year}-01-01`, nth(2, 1, 3), goodFriday, victoria, `${year}-07-01`, nth(8, 1, 1), nth(9, 1, 1), nth(10, 1, 2),
    `${year}-12-25`, `${year}-12-26`].includes(day);
}

const trainID = (t: TrainDay) => `${t.lineCode}|${normalizeTripNumber(t.tripNumber)}`;

function scheduleGroup(day: TrainHistoryDay, weekendTrains: Set<string>): "M-F" | "WKEND" | "HOLIDAY" {
  if ([0, 6].includes(weekday(day.day))) return "WKEND";
  if (!isOntarioHoliday(day.day)) return "M-F";
  const matching = day.trains.filter(t => weekendTrains.has(trainID(t))).length;
  // The app treats any other label as "special" and never predicts from it.
  return matching / day.trains.length >= WEEKEND_MATCH ? "WKEND" : "HOLIDAY";
}

function metrics(delays: number[]): OwnMetrics {
  const late = delays.filter(d => d > 300);
  const minutes = (values: number[]) => values.length ? Math.round(values.reduce((sum, d) => sum + d, 0) / values.length / 6) / 10 : null;
  return {
    timedTrips: delays.length, withinFiveMinutes: delays.length - late.length, averageDelayMinutes: minutes(delays),
    onTimeCount: delays.length - late.length, late5To15Count: late.filter(d => d <= 900).length,
    late15To30Count: late.filter(d => d > 900 && d <= 1800).length, late30PlusCount: late.filter(d => d > 1800).length,
    averageOfLateMinutes: minutes(late),
  };
}

/** Null until there are enough usable completed days in the last 30. */
export function aggregateOwnHistory(saved: TrainHistoryDay[], now = new Date()): OwnHistory | null {
  const today = observationServiceDay(now), earliest = iso(new Date(Date.parse(`${today}T12:00:00Z`) - WINDOW_DAYS * DAY_MS));
  const days = saved.filter(d => d.usable && d.trains.length && d.day < today && d.day >= earliest).sort((x, y) => x.day.localeCompare(y.day));
  if (days.length < MIN_USABLE_DAYS) return null;
  const weekendTrains = new Set(days.filter(d => [0, 6].includes(weekday(d.day))).flatMap(d => d.trains.map(trainID)));
  const trips = new Map<string, { schedule: string; runs: Array<{ day: string; train: TrainDay }> }>();
  const lines = new Map<string, number[]>();
  for (const day of days) {
    const schedule = scheduleGroup(day, weekendTrains);
    for (const train of day.trains) {
      lines.set(train.lineCode, [...lines.get(train.lineCode) ?? [], train.lastDelaySeconds]);
      const key = `${trainID(train)}|${schedule}`, trip = trips.get(key) ?? { schedule, runs: [] };
      trip.runs.push({ day: day.day, train });
      trips.set(key, trip);
    }
  }
  return {
    version: 1, source: OWN_HISTORY_SOURCE, importedAt: now.toISOString(), performanceUpdatedAt: days.at(-1)!.generatedAt,
    from: days[0].day, to: days.at(-1)!.day, days: days.length,
    trips: [...trips.values()].map(({ schedule, runs }) => {
      const latest = runs.at(-1)!.train;
      const name = (pick: (t: TrainDay) => string | undefined) => {
        const code = runs.map(r => pick(r.train)).filter(Boolean).at(-1);
        return code ? STATION_NAMES.get(code) ?? "" : "";
      };
      const counts = new Map<string, number>();
      for (const { train } of runs) if (train.platform) {
        const platform = train.platform.replace(/\s*&\s*/g, "/");
        counts.set(platform, (counts.get(platform) ?? 0) + 1);
      }
      const ranking = [...counts].sort((x, y) => y[1] - x[1] || x[0].localeCompare(y[0]));
      return {
        lineCode: latest.lineCode, tripNumber: latest.tripNumber, variant: "", schedule, start: latest.startTime, end: null,
        origin: name(t => t.originCode), destination: name(t => t.destinationCode),
        ...metrics(runs.map(r => r.train.lastDelaySeconds)), from: runs[0].day, to: runs.at(-1)!.day,
        platform: ranking.length ? { mostUsed: ranking[0][0], observations: ranking[0][1], total: ranking.reduce((sum, p) => sum + p[1], 0) } : null,
      };
    }),
    lines: [...lines].map(([lineCode, delays]) => ({ lineCode, ...metrics(delays) })),
  };
}

/** Cached six hours; too little history is not cached, so it appears as soon as the fifth day is saved. */
export async function readOwnHistory(now = new Date(), open: () => OwnHistoryStore = store): Promise<OwnHistory | null> {
  try {
    const client = open();
    const cached = await client.get<OwnHistory>(CACHE_KEY);
    if (cached) return cached;
    const today = Date.parse(`${observationServiceDay(now)}T12:00:00Z`);
    const keys = Array.from({ length: WINDOW_DAYS }, (_, index) => trainHistoryKey(iso(new Date(today - (index + 1) * DAY_MS))));
    const saved = (await client.mget<Array<TrainHistoryDay | null>>(...keys)).filter((d): d is TrainHistoryDay => d != null);
    const value = aggregateOwnHistory(saved, now);
    if (value) await client.set(CACHE_KEY, value, { ex: CACHE_SECONDS });
    return value;
  } catch (error) {
    console.error("[own-history] read failed", error instanceof Error ? error.message : "Unknown error");
    return null;
  }
}

/** Two missed days mean recording has stopped or is failing. */
export function ownHistoryStale(value: OwnHistory, now = new Date()): boolean {
  return Date.parse(`${observationServiceDay(now)}T12:00:00Z`) - Date.parse(`${value.to}T12:00:00Z`) > 2 * DAY_MS;
}

function store(): OwnHistoryStore {
  const url = process.env.UPSTASH_REDIS_REST_URL, token = process.env.UPSTASH_REDIS_REST_TOKEN;
  if (!url?.startsWith("https://") || !token) throw new Error("Train history store unavailable");
  return new Redis({ url, token });
}
