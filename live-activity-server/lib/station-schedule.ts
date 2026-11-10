/** GO's published train timetable per station, so observed counts can be read against what was scheduled. */
import { fetchAllLines, fetchLineSchedule } from "./go-transit.js";
import { normalizeLineCode } from "./station-observations.js";
import { canonicalPassengerCode } from "./trip-updater.js";
import { torontoParts } from "./swift-date.js";

export interface ScheduledStation {
  /** Minutes after midnight of the service date, sorted; after-midnight runs exceed 1440. */
  times: number[];
  lines: Record<string, number>;
}
export interface ScheduledStationDay { version: 1; day: string; fetchedAt: string; stations: Record<string, ScheduledStation> }

export function trainLineVariants(allLines: unknown): Array<{ lineCode: string; direction: string }> {
  const lines = (allLines as { AllLines?: { Line?: unknown } })?.AllLines?.Line;
  if (!Array.isArray(lines)) throw new Error("Malformed line list");
  const variants = new Map<string, { lineCode: string; direction: string }>();
  for (const line of lines as Array<Record<string, unknown>>) {
    if (line?.IsTrain !== true || typeof line.Code !== "string" || !Array.isArray(line.Variant)) continue;
    for (const variant of line.Variant as Array<Record<string, unknown>>) {
      const direction = typeof variant?.Direction === "string" ? variant.Direction.trim() : "";
      if (/^[NSEW]$/.test(direction)) variants.set(`${line.Code}|${direction}`, { lineCode: line.Code, direction });
    }
  }
  return [...variants.values()];
}

function minutesIntoServiceDate(time: unknown, day: string): number | null {
  const match = typeof time === "string" ? /^(\d{4}-\d{2}-\d{2})[ T](\d{2}):(\d{2})/.exec(time) : null;
  if (!match) return null;
  const dayOffset = Math.round((Date.parse(`${match[1]}T00:00:00Z`) - Date.parse(`${day}T00:00:00Z`)) / 86_400_000);
  if (dayOffset < 0 || dayOffset > 1) return null;
  return dayOffset * 1440 + Number(match[2]) * 60 + Number(match[3]);
}

/** Each scheduled trip counts once per station, even if two line variants list it. */
export function summarizeLineSchedules(payloads: unknown[], day: string, knownCodes: Set<string>, now = new Date()): ScheduledStationDay {
  const stations: Record<string, ScheduledStation> = {};
  const seen = new Set<string>();
  for (const payload of payloads) {
    const lines = (payload as { Lines?: { Line?: unknown } })?.Lines?.Line;
    if (!Array.isArray(lines)) throw new Error("Malformed line schedule");
    for (const line of lines as Array<Record<string, unknown>>) {
      const lineCode = normalizeLineCode(line?.Code);
      for (const trip of Array.isArray(line?.Trip) ? line.Trip as Array<Record<string, unknown>> : []) {
        const tripNumber = String(trip?.Number ?? "").trim();
        if (!tripNumber || !Array.isArray(trip.Stops)) continue;
        for (const stop of trip.Stops as Array<Record<string, unknown>>) {
          const code = canonicalPassengerCode(String(stop?.Code ?? ""));
          const minutes = minutesIntoServiceDate(stop?.Time, day);
          if (!knownCodes.has(code) || minutes == null || seen.has(`${tripNumber}|${code}`)) continue;
          seen.add(`${tripNumber}|${code}`);
          const row = stations[code] ??= { times: [], lines: {} };
          row.times.push(minutes);
          if (lineCode) row.lines[lineCode] = (row.lines[lineCode] ?? 0) + 1;
        }
      }
    }
  }
  for (const row of Object.values(stations)) row.times.sort((a, b) => a - b);
  return { version: 1, day, fetchedAt: now.toISOString(), stations };
}

/** Fails as a whole so a partial timetable is never stored as the day's schedule. */
export async function fetchScheduledDay(day: string, knownCodes: Set<string>, now = new Date()): Promise<ScheduledStationDay> {
  const date = day.replaceAll("-", "");
  const variants = trainLineVariants(await fetchAllLines(date));
  if (!variants.length) throw new Error("No train lines scheduled");
  const payloads = await Promise.all(variants.map(v => fetchLineSchedule(date, v.lineCode, v.direction)));
  return summarizeLineSchedules(payloads, day, knownCodes, now);
}

/** Minutes after the service date's midnight; the 00:00–03:59 tail belongs to the previous service day. */
export function serviceMinutes(now: Date): number {
  const p = torontoParts(now);
  return (p.hour < 4 ? 1440 : 0) + p.hour * 60 + p.minute;
}

export function stationToday(schedule: ScheduledStationDay | null, code: string, observed: number, now = new Date()) {
  const row = schedule?.stations[code];
  if (!row) return { scheduled: null, scheduledSoFar: null, observed };
  const current = serviceMinutes(now);
  return { scheduled: row.times.length, scheduledSoFar: row.times.filter(minutes => minutes <= current).length, observed };
}
