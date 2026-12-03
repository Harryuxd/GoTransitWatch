/** Public station event evidence; independent of rider records. */
import { Redis } from '@upstash/redis';
import { dateFromTransitTime, extractActiveTrains } from './go-transit.js';
import { canonicalPassengerCode as canonical } from './trip-updater.js';
import { decodeSwiftDate, encodeSwiftDate, torontoParts } from './swift-date.js';
import { observationServiceDay, type Station, type ObservedTrip } from './station-observations.js';
import type { ScheduledStationDay } from './station-schedule.js';
export const PERFORMANCE_PREFIX = 'station-performance:v1:';
export interface StationEvent {
  id: string; stationCode: string; tripNumber: string; serviceDay: string;
  kind: 'arrival' | 'departure'; at: string; sourceAt: string; delaySeconds: number;
  evidence: 'stopped' | 'movement' | 'progression' | 'confirmed-cancellation';
  destinationCode?: string;
}
interface PendingStop { stationCode: string; sourceAt: string; delaySeconds: number; terminal: boolean; destinationCode?: string }
export interface EventState { startedAt: string; updatedAt: string; pending: Record<string, PendingStop>; coverage?: Record<string, { firstAt: string; lastAt: string; polls: number }> }
export function tripServiceDay(start: string, at: Date) {
  const local = torontoParts(at), [hour, minute] = start.split(':').map(Number);
  const civil = new Date(Date.UTC(local.year, local.month - 1, local.day - (hour * 60 + minute > local.hour * 60 + local.minute + 60 ? 1 : 0))).toISOString().slice(0, 10);
  const startAt = dateFromTransitTime(`${civil} ${start.padStart(5, '0')}:00`, encodeSwiftDate(at));
  return observationServiceDay(startAt == null ? at : decodeSwiftDate(startAt));
}
export function trackStationEvents(feed: unknown, stations: Station[], previous: EventState | null, now = new Date()) {
  const known = new Set(stations.map(s => s.code));
  const pending = { ...previous?.pending };
  const events: StationEvent[] = [];
  for (const [key, stop] of Object.entries(pending)) {
    if (now.getTime() - Date.parse(stop.sourceAt) > 30 * 60000) delete pending[key];
  }
  for (const row of extractActiveTrains(feed)) {
    const raw = row as unknown as Record<string, unknown>;
    const tripNumber = String(row.TripNumber ?? '').trim();
    const start = typeof raw.StartTime === 'string' ? raw.StartTime : '';
    const modified = row.ModifiedDate ?? '';
    if (!tripNumber || tripNumber.length > 32 || !/^\d{1,2}:\d{2}$/.test(start) ||
        !/^\d{4}-\d{2}-\d{2}[ T]\d{2}:\d{2}:\d{2}$/.test(modified)) continue;
    const timestamp = dateFromTransitTime(modified, encodeSwiftDate(now));
    if (timestamp == null) continue;
    const at = decodeSwiftDate(timestamp), age = now.getTime() - at.getTime();
    if (age > 180000 || age < 0 || typeof row.DelaySeconds !== 'number' || !Number.isFinite(row.DelaySeconds) || Math.abs(row.DelaySeconds) > 86400) continue;
    const sourceAt = at.toISOString();
    const [hour, minute] = start.split(':').map(Number);
    if (hour > 23 || minute > 59) continue;
    const serviceDay = tripServiceDay(start, at);
    const identity = `${serviceDay}|${tripNumber}|${start}`;
    const stationCode = canonical(String(row.AtStationCode ?? ''));
    const first = canonical(String(row.FirstStopCode ?? row.OriginCode ?? ''));
    const last = canonical(String(row.LastStopCode ?? row.DestinationCode ?? ''));
    const delaySeconds = Math.max(0, row.DelaySeconds);
    const emit = (stop: string, kind: StationEvent['kind'], evidence: StationEvent['evidence'], delay = delaySeconds, destination = last) => {
      events.push({ id: `${identity}|${stop}|${kind}`, stationCode: stop, tripNumber, serviceDay,
        kind, at: sourceAt, sourceAt, delaySeconds: delay, evidence,
        destinationCode: known.has(destination) ? destination : undefined });
    };
    const prior = pending[identity];
    if (prior && sourceAt <= prior.sourceAt) continue;
    if (prior && (row.IsInMotion === true && stationCode === prior.stationCode ||
      canonical(String(row.PrevStopCode ?? '')) === prior.stationCode && known.has(stationCode) && stationCode !== prior.stationCode)) {
      if (!prior.terminal) emit(prior.stationCode, 'departure', row.IsInMotion === true && stationCode === prior.stationCode ? 'movement' : 'progression', row.IsInMotion === true && stationCode === prior.stationCode ? delaySeconds : prior.delaySeconds, known.has(last) ? last : prior.destinationCode ?? '');
      delete pending[identity];
    }
    if (!known.has(stationCode)) continue;
    if (row.Status === 'C' || row.Status === 'Cancelled') {
      if (known.has(first) && stationCode !== first) emit(stationCode, 'arrival', 'confirmed-cancellation');
      if (known.has(last) && stationCode !== last) emit(stationCode, 'departure', 'confirmed-cancellation');
      delete pending[identity]; continue;
    }
    if (row.IsInMotion !== false) continue;
    if (known.has(first) && stationCode !== first) emit(stationCode, 'arrival', 'stopped');
    if (known.has(last)) pending[identity] = { stationCode, sourceAt, delaySeconds, terminal: stationCode === last, destinationCode: last };
  }
  const coverage = { ...previous?.coverage };
  const today = observationServiceDay(now), stamp = now.toISOString(), priorCoverage = coverage[today];
  coverage[today] = { firstAt: priorCoverage?.firstAt ?? stamp, lastAt: stamp,
    polls: (priorCoverage?.polls ?? 0) + (priorCoverage && previous?.updatedAt === stamp ? 0 : 1) };
  for (const day of Object.keys(coverage)) if (!civilDays(now, 35).includes(day)) delete coverage[day];
  return { events, state: { startedAt: previous?.startedAt ?? stamp, updatedAt: stamp, pending, coverage } satisfies EventState };
}
/** Recover only arrivals with stopped samples and known endpoints; old samples cannot establish departures. */
export function backfillArrivalEvents(records: ObservedTrip[], knownCodes: Set<string>): StationEvent[] {
  return records.flatMap(record => {
    if (!record.originCode || !knownCodes.has(record.originCode) || record.stationCode === record.originCode || !knownCodes.has(record.stationCode)) return [];
    const sample = [...record.samples].sort((a, b) => a.at.localeCompare(b.at))[0];
    if (!sample || !Number.isFinite(sample.delaySeconds)) return [];
    const serviceDay = tripServiceDay(record.startTime, new Date(sample.at));
    return [{ id: `${serviceDay}|${record.tripNumber}|${record.startTime}|${record.stationCode}|arrival`,
      stationCode: record.stationCode, tripNumber: record.tripNumber, serviceDay,
      kind: 'arrival' as const, at: sample.at, sourceAt: sample.at, delaySeconds: sample.delaySeconds, evidence: 'stopped' as const,
      destinationCode: record.destinationCode && knownCodes.has(record.destinationCode) ? record.destinationCode : undefined }];
  });
}
export async function collectStationEvents(client: Redis, feed: unknown, stations: Station[], now: Date) {
  const previous = await client.get<EventState>(`${PERFORMANCE_PREFIX}state`);
  const { events, state } = trackStationEvents(feed, stations, previous, now);
  // Once at rollout: backfill only the evidence retained by the old collector.
  if (!previous) {
    const legacyDays = civilDays(now, 9), knownCodes = new Set(stations.map(s => s.code));
    // Keep the initial REST responses bounded to one day's public records, rather
    // than returning the entire retained network history in one pipeline response.
    for (const day of legacyDays) {
      const records = await client.hgetall<Record<string, ObservedTrip>>(`station-dashboard:v1:day:${day}`);
      events.push(...backfillArrivalEvents(Object.values(records ?? {}), knownCodes));
    }
    const schedules = await client.mget<Array<ScheduledStationDay | null>>(...legacyDays.map(day => `station-dashboard:v1:schedule:${day}`));
    for (const schedule of schedules) {
      if (schedule) await client.set(`${PERFORMANCE_PREFIX}schedule:${schedule.day}`, schedule, { ex: 35 * 86400 });
    }
  }
  const days = new Map<string, Record<string, StationEvent>>();
  for (const event of events) {
    const bucket = days.get(event.serviceDay) ?? {};
    bucket[event.id] = event; days.set(event.serviceDay, bucket);
  }
  for (const [day, bucket] of days) {
    const key = `${PERFORMANCE_PREFIX}events:${day}`, ids = Object.keys(bucket);
    const existing = await client.hmget<Record<string, StationEvent | null>>(key, ...ids) ?? {};
    const additions = Object.fromEntries(ids.filter(id => !existing[id]).map(id => [id, bucket[id]]));
    if (!Object.keys(additions).length) continue;
    const byStation = new Map<string, StationEvent[]>();
    for (const event of Object.values(additions)) byStation.set(event.stationCode, [...byStation.get(event.stationCode) ?? [], event]);
    const summaryKey = `${PERFORMANCE_PREFIX}daily:${day}`, codes = [...byStation.keys()];
    const prior = await client.hmget<Record<string, DailyStationPerformance | null>>(summaryKey, ...codes) ?? {};
    const updates = Object.fromEntries(codes.map(code => [code, mergeDailyPerformance(prior[code] ?? null, byStation.get(code)!, code, day, now)]));
    // Commit deduplication and counters together so a retry cannot lose or double-count an event.
    await client.multi().hset(key, additions).expire(key, 9 * 86400)
      .hset(summaryKey, updates).expire(summaryKey, 35 * 86400).exec();
  }
  await client.set(`${PERFORMANCE_PREFIX}state`, state, { ex: 35 * 86400 });
}
function civilDays(now: Date, count: number) {
  const day = observationServiceDay(now);
  return Array.from({ length: count }, (_, i) => new Date(Date.parse(`${day}T12:00:00Z`) - i * 86400000).toISOString().slice(0, 10));
}
function totals(events: Array<Pick<StationEvent, "delaySeconds" | "evidence">>) {
  const timed = events.filter(e => e.evidence !== 'confirmed-cancellation');
  return { count: events.length, timed: timed.length, onTime: timed.filter(e => e.delaySeconds < 180).length,
    late: timed.filter(e => e.delaySeconds >= 180 && e.delaySeconds < 900).length,
    veryLate: timed.filter(e => e.delaySeconds >= 900).length, cancelled: events.length - timed.length,
    averageDelayMinutes: timed.length ? timed.reduce((sum, e) => sum + e.delaySeconds, 0) / timed.length / 60 : null };
}
export interface DailyStationPerformance {
  stationCode: string; day: string;
  arrivals: ReturnType<typeof totals>; departures: ReturnType<typeof totals>;
  hourly: number[]; recentEvents: Array<Pick<StationEvent, "at" | "kind" | "delaySeconds" | "evidence">>;
}
function combineTotals(items: Array<ReturnType<typeof totals>>) {
  const result = totals([]);
  let delayMinutes = 0;
  for (const item of items) {
    result.count += item.count; result.timed += item.timed; result.onTime += item.onTime;
    result.late += item.late; result.veryLate += item.veryLate; result.cancelled += item.cancelled;
    delayMinutes += (item.averageDelayMinutes ?? 0) * item.timed;
  }
  result.averageDelayMinutes = result.timed ? delayMinutes / result.timed : null;
  return result;
}
export function mergeDailyPerformance(previous: DailyStationPerformance | null, additions: StationEvent[], code: string, day: string, now: Date): DailyStationPerformance {
  const events = [...new Map(additions.filter(e => e.stationCode === code && e.serviceDay === day).map(e => [e.id, e])).values()];
  const hourly = previous?.hourly.slice() ?? Array<number>(24).fill(0);
  for (const event of events) if (event.kind === 'departure' && event.evidence !== 'confirmed-cancellation') hourly[torontoParts(new Date(event.at)).hour]++;
  return { stationCode: code, day,
    arrivals: combineTotals([previous?.arrivals ?? totals([]), totals(events.filter(e => e.kind === 'arrival'))]),
    departures: combineTotals([previous?.departures ?? totals([]), totals(events.filter(e => e.kind === 'departure'))]),
    hourly,
    recentEvents: [...previous?.recentEvents ?? [], ...events].filter(e => Date.parse(e.at) >= now.getTime() - 3 * 3600000 && Date.parse(e.at) <= now.getTime())
      .map(({ at, kind, delaySeconds, evidence }) => ({ at, kind, delaySeconds, evidence })),
  };
}
/** Pure sample adapter used by backfill/fixtures/tests; production reads compact daily summaries. */
export function summarizePerformance(code: string, events: StationEvent[], schedules: ScheduledStationDay[], state: EventState | null, now = new Date()) {
  const byDay = new Map<string, StationEvent[]>();
  for (const event of new Map(events.filter(e => e.stationCode === code && Date.parse(e.at) <= now.getTime()).map(e => [e.id, e])).values()) {
    byDay.set(event.serviceDay, [...byDay.get(event.serviceDay) ?? [], event]);
  }
  return summarizeDailyPerformance(code, [...byDay].map(([day, records]) => mergeDailyPerformance(null, records, code, day, now)), schedules, state, now);
}
export function summarizeDailyPerformance(code: string, summaries: DailyStationPerformance[], schedules: ScheduledStationDay[], state: EventState | null, now = new Date()) {
  const days = civilDays(now, 35);
  const stationDays = summaries.filter(d => d.stationCode === code);
  const stationEvents = stationDays.flatMap(d => d.recentEvents);
  const recent = stationEvents.filter(e => Date.parse(e.at) >= now.getTime() - 3 * 3600000 && Date.parse(e.at) <= now.getTime());
  const periods = [1, 2, 7, 30].map(length => {
    const periodDays = length === 2 ? [days[1]] : days.slice(0, length);
    const subset = stationDays.filter(d => periodDays.includes(d.day));
    const coveredDays = periodDays.filter(day => state?.coverage ? state.coverage[day] != null : state && day === observationServiceDay(new Date(state.startedAt))).length;
    return { id: length === 2 ? 'yesterday' : length === 1 ? 'today' : `${length}days`, coveredDays, requestedDays: periodDays.length,
      arrivals: combineTotals(subset.map(d => d.arrivals)), departures: combineTotals(subset.map(d => d.departures)),
      hourly: Array.from({ length: 24 }, (_, hour) => ({ hour,
        count: subset.reduce((sum, d) => sum + (d.hourly[hour] ?? 0), 0) })) };
  });
  const weekday = new Date(`${days[0]}T12:00:00Z`).getUTCDay();
  const matches = schedules.filter(s => days.slice(1, 29).includes(s.day) && new Date(`${s.day}T12:00:00Z`).getUTCDay() === weekday && s.stations[code]);
  return { version: 1, stationCode: code, generatedAt: now.toISOString(), updatedAt: state?.updatedAt ?? null,
    startedAt: state?.startedAt ?? null, approximate: true, cancellationCoverage: 'explicit-only',
    recent: { arrivals: totals(recent.filter(e => e.kind === 'arrival')), departures: totals(recent.filter(e => e.kind === 'departure')) },
    series: recent.filter(e => e.evidence !== 'confirmed-cancellation').sort((a,b) => a.at.localeCompare(b.at)).map(e => ({ at: e.at, kind: e.kind, delayMinutes: e.delaySeconds / 60 })),
    periods, comparisonDays: matches.length,
    normalHourly: Array.from({ length: 24 }, (_, hour) => ({ hour, count: matches.length ? matches.reduce((sum, s) => sum + s.stations[code].times.filter(t => Math.floor(t / 60) % 24 === hour).length, 0) / matches.length : null })) };
}
/** Read one station's bounded daily counters, never 35 days of network-wide raw samples. */
export async function readStationDaySummaries(client: Redis, code: string, now: Date) {
  const days = civilDays(now, 35), pipeline = client.pipeline();
  pipeline.get(`${PERFORMANCE_PREFIX}state`);
  for (const day of days) pipeline.hmget(`${PERFORMANCE_PREFIX}daily:${day}`, code);
  pipeline.mget(...days.slice(0, 29).map(day => `${PERFORMANCE_PREFIX}schedule:${day}`));
  const result = await pipeline.exec();
  return {
    state: result[0] as EventState | null,
    summaries: result.slice(1, 36).flatMap(bucket => {
      const value = (bucket as Record<string, DailyStationPerformance | null> | null)?.[code];
      return value ? [value] : [];
    }),
    schedules: ((result[36] ?? []) as Array<ScheduledStationDay | null>).filter((s): s is ScheduledStationDay => s != null),
  };
}
const memory = new Map<string, { at: number; value: ReturnType<typeof summarizePerformance> }>();
const pendingReads = new Map<string, Promise<ReturnType<typeof summarizePerformance>>>();
export async function readStationPerformance(code: string, now = new Date()) {
  const cached = memory.get(code);
  if (cached && now.getTime() - cached.at < 30000) return cached.value;
  const pending = pendingReads.get(code); if (pending) return pending;
  const task = (async () => {
    const url = process.env.UPSTASH_REDIS_REST_URL, token = process.env.UPSTASH_REDIS_REST_TOKEN;
    if (!url || !token) return summarizePerformance(code, [], [], null, now);
    const raw = await readStationDaySummaries(new Redis({ url, token }), code, now);
    const value = summarizeDailyPerformance(code, raw.summaries, raw.schedules, raw.state, now);
    memory.set(code, { at: now.getTime(), value }); return value;
  })();
  pendingReads.set(code, task);
  try { return await task; } finally { pendingReads.delete(code); }
}
