/** One observed station call per train service, grouped by its published destination. */
import { Redis } from '@upstash/redis';
import { trackStationEvents, backfillArrivalEvents, tripServiceDay, type StationEvent, type EventState } from './station-performance.js';
import { observationServiceDay, type Station, type ObservedTrip } from './station-observations.js';

export const DIRECTION_PREFIX = 'station-directions:v1:';
export interface TrainCall {
  id: string; stationCode: string; day: string; destinationCode: string | null;
  at: string; metadataAt: string; kind: 'arrival' | 'departure'; delaySeconds: number; cancelled: boolean;
}
interface Counter { count: number; timed: number; onTime: number; late: number; veryLate: number; cancelled: number; delaySecondsTotal: number }
export interface DirectionDay { stationCode: string; day: string; destinations: Record<string, Counter> }
const emptyCounter = (): Counter => ({ count: 0, timed: 0, onTime: 0, late: 0, veryLate: 0, cancelled: 0, delaySecondsTotal: 0 });
function days(now: Date, count: number) {
  const day = observationServiceDay(now);
  return Array.from({ length: count }, (_, i) => new Date(Date.parse(`${day}T12:00:00Z`) - i * 86400000).toISOString().slice(0, 10));
}
export function callFromEvent(event: StationEvent, knownCodes: Set<string>): TrainCall | null {
  const parts = event.id.split('|');
  if (parts.length !== 5 || !/^\d{1,2}:\d{2}$/.test(parts[2]) || !['arrival', 'departure'].includes(parts[4]) ||
      !knownCodes.has(event.stationCode) || !Number.isFinite(event.delaySeconds) || Math.abs(event.delaySeconds) > 86400 || !Number.isFinite(Date.parse(event.at))) return null;
  const id = `${parts[0]}|${parts[1]}|${parts[2].padStart(5, '0')}|${event.stationCode}`;
  return { id, stationCode: event.stationCode, day: event.serviceDay,
    destinationCode: event.destinationCode && knownCodes.has(event.destinationCode) ? event.destinationCode : null,
    at: event.at, metadataAt: event.sourceAt, kind: event.kind, delaySeconds: Math.max(0, event.delaySeconds), cancelled: event.evidence === 'confirmed-cancellation' };
}
/** Departure evidence refines an earlier arrival, rather than adding a second train. */
export function chooseCall(previous: TrainCall | null, incoming: TrainCall): TrainCall {
  if (!previous) return incoming;
  const rank = (call: TrainCall) => call.cancelled ? 3 : call.kind === 'departure' ? 2 : 1;
  if (rank(incoming) > rank(previous)) return { ...incoming, destinationCode: incoming.destinationCode ?? previous.destinationCode };
  if (rank(incoming) === rank(previous) && incoming.destinationCode &&
      (!previous.destinationCode || incoming.metadataAt > previous.metadataAt && incoming.destinationCode !== previous.destinationCode)) {
    // Keep the first timing evidence while accepting a later explicitly published destination.
    return { ...previous, destinationCode: incoming.destinationCode, metadataAt: incoming.metadataAt };
  }
  return previous;
}
export function applyCallChanges(previous: DirectionDay | null, stationCode: string, day: string, changes: Array<{ before: TrainCall | null; after: TrainCall }>): DirectionDay {
  const destinations = Object.fromEntries(Object.entries(previous?.destinations ?? {}).map(([key, value]) => [key, { ...value }]));
  const adjust = (call: TrainCall, delta: number) => {
    const key = call.destinationCode ?? 'unknown', value = destinations[key] ?? emptyCounter();
    value.count += delta;
    if (call.cancelled) value.cancelled += delta;
    else {
      value.timed += delta; value.delaySecondsTotal += delta * call.delaySeconds;
      if (call.delaySeconds < 180) value.onTime += delta;
      else if (call.delaySeconds < 900) value.late += delta;
      else value.veryLate += delta;
    }
    destinations[key] = value;
  };
  for (const change of changes) { if (change.before) adjust(change.before, -1); adjust(change.after, 1); }
  return { stationCode, day, destinations };
}
async function storeCalls(client: Redis, events: StationEvent[], stations: Station[]) {
  const known = new Set(stations.map(s => s.code)), byDay = new Map<string, Map<string, TrainCall>>();
  for (const event of events) {
    const call = callFromEvent(event, known); if (!call) continue;
    const bucket = byDay.get(call.day) ?? new Map<string, TrainCall>();
    bucket.set(call.id, chooseCall(bucket.get(call.id) ?? null, call)); byDay.set(call.day, bucket);
  }
  for (const [day, incoming] of byDay) {
    const ledgerKey = `${DIRECTION_PREFIX}calls:${day}`, summaryKey = `${DIRECTION_PREFIX}daily:${day}`;
    const ids = [...incoming.keys()];
    const previous = await client.hmget<Record<string, TrainCall | null>>(ledgerKey, ...ids) ?? {};
    const changes = ids.flatMap(id => {
      const before = previous[id] ?? null, after = chooseCall(before, incoming.get(id)!);
      return after === before ? [] : [{ before, after }];
    });
    if (!changes.length) continue;
    const codes = [...new Set(changes.map(c => c.after.stationCode))];
    const priorDays = await client.hmget<Record<string, DirectionDay | null>>(summaryKey, ...codes) ?? {};
    const summaries = Object.fromEntries(codes.map(code => [code, applyCallChanges(priorDays[code] ?? null, code, day, changes.filter(c => c.after.stationCode === code))]));
    await client.multi()
      .hset(ledgerKey, Object.fromEntries(changes.map(c => [c.after.id, c.after]))).expire(ledgerKey, 9 * 86400)
      .hset(summaryKey, summaries).expire(summaryKey, 35 * 86400).exec();
  }
}
/** Called only within the existing station collector's cadence/overlap guard. */
export async function collectStationDirections(client: Redis, feed: unknown, stations: Station[], now: Date) {
  const stateKey = `${DIRECTION_PREFIX}state`, previous = await client.get<EventState>(stateKey);
  // Initial retained-history reads can take longer than one ordinary poll. A
  // short migration lease prevents a second instance from overlapping that work.
  if (!previous && !await client.set(`${DIRECTION_PREFIX}migration`, '1', { nx: true, ex: 120 })) return;
  const tracked = trackStationEvents(feed, stations, previous, now);
  if (!previous) {
    const known = new Set(stations.map(s => s.code));
    for (const day of days(now, 9)) {
      // One retained day per response. Never guess directions for compact older counters.
      const [records, stored] = await Promise.all([
        client.hgetall<Record<string, ObservedTrip>>(`station-dashboard:v1:day:${day}`),
        client.hgetall<Record<string, StationEvent>>(`station-performance:v1:events:${day}`),
      ]);
      const arrivals = backfillArrivalEvents(Object.values(records ?? {}), known);
      const destinations = new Map<string, string>();
      // Origin samples cannot establish an arrival, but their explicit endpoint
      // metadata can classify a separately confirmed departure from that origin.
      for (const record of Object.values(records ?? {})) {
        if (!record.destinationCode || !known.has(record.destinationCode) || !/^\d{1,2}:\d{2}$/.test(record.startTime)) continue;
        const sample = [...record.samples].sort((a, b) => a.at.localeCompare(b.at))[0];
        if (!sample || !Number.isFinite(Date.parse(sample.at))) continue;
        destinations.set(`${tripServiceDay(record.startTime, new Date(sample.at))}|${record.tripNumber}|${record.startTime.padStart(5, '0')}`, record.destinationCode);
      }
      const eventKey = (event: StationEvent) => {
        const parts = event.id.split('|'); return `${parts[0]}|${parts[1]}|${(parts[2] ?? '').padStart(5, '0')}`;
      };
      const recovered = Object.values(stored ?? {}).map(event => ({ ...event,
        destinationCode: event.destinationCode ?? destinations.get(eventKey(event)) }));
      await storeCalls(client, [...arrivals, ...recovered], stations);
    }
  }
  await storeCalls(client, tracked.events, stations);
  // Setting state last makes a partially interrupted migration safe to retry.
  await client.set(stateKey, tracked.state, { ex: 35 * 86400 });
}
export function summarizeDirections(code: string, summaries: DirectionDay[], state: EventState | null, stations: Station[], now = new Date()) {
  const calendarDays = days(now, 35), names = new Map(stations.map(s => [s.code, s.name]));
  const periods = [1, 2, 7, 30].map(length => {
    const periodDays = length === 2 ? [calendarDays[1]] : calendarDays.slice(0, length);
    const included = summaries.filter(s => s.stationCode === code && periodDays.includes(s.day));
    const combined: Record<string, Counter> = {};
    for (const summary of included) for (const [destination, counter] of Object.entries(summary.destinations)) {
      const total = combined[destination] ?? emptyCounter();
      for (const key of Object.keys(total) as Array<keyof Counter>) total[key] += counter[key];
      combined[destination] = total;
    }
    return { id: length === 2 ? 'yesterday' : length === 1 ? 'today' : `${length}days`, requestedDays: periodDays.length,
      observedDays: included.filter(s => Object.values(s.destinations).some(v => v.count > 0)).length,
      unclassified: combined.unknown?.count ?? 0,
      directions: Object.entries(combined).filter(([destination, total]) => names.has(destination) && total.count > 0)
        .map(([destinationCode, total]) => ({ destinationCode, destinationName: names.get(destinationCode)!, totals: {
          count: total.count, timed: total.timed, onTime: total.onTime, late: total.late, veryLate: total.veryLate, cancelled: total.cancelled,
          averageDelayMinutes: total.timed ? total.delaySecondsTotal / total.timed / 60 : null,
        } })).sort((a, b) => Number(b.destinationCode === 'UN') - Number(a.destinationCode === 'UN') || a.destinationName.localeCompare(b.destinationName)),
    };
  });
  return { version: 1, stationCode: code, updatedAt: state?.updatedAt ?? null, startedAt: state?.startedAt ?? null, periods };
}
const memory = new Map<string, { at: number; value: ReturnType<typeof summarizeDirections> }>();
const pending = new Map<string, Promise<ReturnType<typeof summarizeDirections>>>();
export async function readStationDirections(code: string, stations: Station[], now = new Date()) {
  const cached = memory.get(code); if (cached && now.getTime() - cached.at < 30000) return cached.value;
  const existing = pending.get(code); if (existing) return existing;
  const work = (async () => {
    const url = process.env.UPSTASH_REDIS_REST_URL, token = process.env.UPSTASH_REDIS_REST_TOKEN;
    if (!url || !token) return summarizeDirections(code, [], null, stations, now);
    const client = new Redis({ url, token }), pipeline = client.pipeline();
    pipeline.get(`${DIRECTION_PREFIX}state`);
    for (const day of days(now, 30)) pipeline.hmget(`${DIRECTION_PREFIX}daily:${day}`, code);
    const result = await pipeline.exec();
    const summaries = result.slice(1).flatMap(value => (value as Record<string, DirectionDay | null> | null)?.[code] ? [(value as Record<string, DirectionDay>)[code]] : []);
    const value = summarizeDirections(code, summaries, result[0] as EventState | null, stations, now);
    if (memory.size >= 100) memory.delete(memory.keys().next().value!);
    memory.set(code, { at: now.getTime(), value }); return value;
  })();
  pending.set(code, work);
  try { return await work; } finally { pending.delete(code); }
}
