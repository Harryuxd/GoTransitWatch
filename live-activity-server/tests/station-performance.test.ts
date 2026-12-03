import { test } from 'node:test';
import assert from 'node:assert/strict';
import { trackStationEvents, summarizePerformance, type StationEvent, type EventState } from '../lib/station-performance.js';
const stations = ['UN', 'BR', 'BE'].map(code => ({ code, name: code, lat: 0, lng: 0, lines: ['KI'] }));
const now = new Date('2026-12-02T17:00:00Z');
const train = (overrides = {}) => ({ TripNumber: '3501', StartTime: '11:30', AtStationCode: 'BR', FirstStopCode: 'UN', LastStopCode: 'BE',
  ModifiedDate: '2026-12-02 11:59:00', IsInMotion: false, DelaySeconds: 180, ...overrides });
const feed = (...rows: unknown[]) => ({ ServiceataGlance: { Trains: rows } });

test('arrival then explicit movement produces one departure; repeated timestamps do not', () => {
  const first = trackStationEvents(feed(train()), stations, null, now);
  assert.equal(first.events[0].kind, 'arrival');
  assert.deepEqual(trackStationEvents(feed(train()), stations, first.state, now).events, []);
  const next = trackStationEvents(feed(train({ IsInMotion: true, ModifiedDate: '2026-12-02 12:00:00' })), stations, first.state, now);
  assert.equal(next.events.length, 1); assert.equal(next.events[0].kind, 'departure');
  assert.equal(next.events[0].evidence, 'movement');
});
test('missing, moving-only, stale, malformed and unknown stops never fabricate events', () => {
  for (const row of [train({ IsInMotion: true }), train({ ModifiedDate: '2026-12-02 11:50:00' }), train({ ModifiedDate: '12:00:00' }),
    train({ AtStationCode: 'JOHN' }), train({ DelaySeconds: NaN }), train({ StartTime: '25:00' })]) {
    assert.deepEqual(trackStationEvents(feed(row), stations, null, now).events, []);
  }
  const state = trackStationEvents(feed(train()), stations, null, now).state;
  assert.deepEqual(trackStationEvents(feed(), stations, state, now).events, []);
});
test('origin arrival and terminal departure are excluded', () => {
  assert.equal(trackStationEvents(feed(train({ AtStationCode: 'UN' })), stations, null, now).events.length, 0);
  const first = trackStationEvents(feed(train({ AtStationCode: 'BE' })), stations, null, now);
  assert.equal(first.events[0].kind, 'arrival');
  assert.equal(trackStationEvents(feed(train({ AtStationCode: 'BE', IsInMotion: true, ModifiedDate: '2026-12-02 12:00:00' })), stations, first.state, now).events.length, 0);
});
test('explicit passenger-stop progression confirms departure but NextStop alone does not', () => {
  const state = trackStationEvents(feed(train()), stations, null, now).state;
  assert.equal(trackStationEvents(feed(train({ AtStationCode: '', NextStopCode: 'BE', ModifiedDate: '2026-12-02 12:00:00' })), stations, state, now).events.length, 0);
  const next = trackStationEvents(feed(train({ AtStationCode: 'BE', PrevStopCode: 'BR', ModifiedDate: '2026-12-02 12:00:00' })), stations, state, now);
  assert.equal(next.events.filter(e => e.kind === 'departure').length, 1);
});
test('explicit cancellation is distinct from delays', () => {
  const result = trackStationEvents(feed(train({ Status: 'C' })), stations, null, now);
  assert.equal(result.events.length, 2);
  assert.ok(result.events.every(e => e.evidence === 'confirmed-cancellation'));
});
const event = (id: string, delaySeconds: number, extra: Partial<StationEvent> = {}): StationEvent => ({ id, stationCode: 'BR', tripNumber: id, serviceDay: '2026-12-02', kind: 'departure', at: '2026-12-02T16:59:00Z', sourceAt: '2026-12-02T16:59:00Z', evidence: 'movement', delaySeconds, ...extra });
const state: EventState = { startedAt: '2026-12-02T15:00:00Z', updatedAt: now.toISOString(), pending: {} };
test('buckets respect 3/15 minute boundaries, deduplicate and leave empty averages unknown', () => {
  const events = [event('a', 179), event('b', 180), event('c', 899), event('d', 900), event('e', 0, { evidence: 'confirmed-cancellation' })];
  const result = summarizePerformance('BR', [...events, events[0]], [], state, now);
  assert.deepEqual([result.recent.departures.onTime, result.recent.departures.late, result.recent.departures.veryLate, result.recent.departures.cancelled], [1, 2, 1, 1]);
  assert.equal(result.periods[3].coveredDays, 1);
  const empty = summarizePerformance('UN', events, [], null, now);
  assert.equal(empty.recent.departures.averageDelayMinutes, null); assert.equal(empty.periods[0].coveredDays, 0);
  assert.equal(empty.normalHourly[0].count, null);
});
test('three-hour window excludes future samples and prior-window events', () => {
  const result = summarizePerformance('BR', [event('a', 0, { at: '2026-12-02T13:59:59Z' }), event('b', 0, { at: '2026-12-02T17:00:01Z' }), event('c', 60)], [], state, now);
  assert.equal(result.recent.departures.count, 1);
});
test('overnight train identity survives the 04:00 rollover and DST', () => {
  for (const date of ['2026-12-02', '2026-11-01']) {
    const dateNow = new Date(`${date}T09:01:00Z`);
    const first = trackStationEvents(feed(train({ StartTime: '23:30', ModifiedDate: `${date} 03:59:00` })), stations, null, dateNow);
    // On DST fallback date 09:01Z is 04:01 local; both samples are fresh.
    assert.equal(first.events.length, 1);
    const next = trackStationEvents(feed(train({ StartTime: '23:30', IsInMotion: true, ModifiedDate: `${date} 04:00:00` })), stations, first.state, dateNow);
    assert.equal(next.events[0].kind, 'departure');
    assert.equal(next.events[0].serviceDay, first.events[0].serviceDay);
  }
});
test('same-weekday comparison averages only available matching station schedules', () => {
  const schedule = (day: string, times: number[]) => ({ version: 1 as const, day, fetchedAt: now.toISOString(), stations: { BR: { times, lines: {} } } });
  const result = summarizePerformance('BR', [], [schedule('2026-11-25', [720, 725]), schedule('2026-11-18', [730]), schedule('2026-11-24', [720])], state, now);
  assert.equal(result.comparisonDays, 2); assert.equal(result.normalHourly[12].count, 1.5);
});

test('backfill recovers first stopped arrival only, never departures or origin arrivals', async () => {
  const { backfillArrivalEvents } = await import('../lib/station-performance.js');
  const records = [{ stationCode: 'BR', tripNumber: '3501', startTime: '11:30', serviceDay: '2026-12-02', originCode: 'UN',
    samples: [{ at: '2026-12-02T16:59:00Z', delaySeconds: 120 }, { at: '2026-12-02T16:58:00Z', delaySeconds: 60 }] }];
  const result = backfillArrivalEvents(records, new Set(['UN', 'BR']));
  assert.equal(result.length, 1); assert.equal(result[0].kind, 'arrival'); assert.equal(result[0].delaySeconds, 60);
  assert.equal(backfillArrivalEvents([{ ...records[0], stationCode: 'UN' }], new Set(['UN', 'BR'])).length, 0);
});

test('whole-day collection gaps do not count as recording coverage', () => {
  const result = summarizePerformance('BR', [], [], { ...state, startedAt: '2026-11-25T15:00:00Z', coverage: {
    '2026-11-25': { firstAt: '2026-11-25T15:00:00Z', lastAt: '2026-11-25T16:00:00Z', polls: 60 },
    '2026-12-02': { firstAt: now.toISOString(), lastAt: now.toISOString(), polls: 1 },
  } }, now);
  assert.equal(result.periods.find(p => p.id === '30days')?.coveredDays, 2);
  assert.equal(result.periods.find(p => p.id === 'yesterday')?.coveredDays, 0);
});

test('incremental daily rollups match raw totals and retain counters after recent points age out', async () => {
  const { mergeDailyPerformance, summarizeDailyPerformance } = await import('../lib/station-performance.js');
  const arrivals = [event('arr', 60, { kind: 'arrival' })];
  const departures = [event('dep1', 180), event('dep2', 900)];
  let day = mergeDailyPerformance(null, arrivals, 'BR', '2026-12-02', now);
  day = mergeDailyPerformance(day, departures, 'BR', '2026-12-02', now);
  assert.deepEqual(summarizeDailyPerformance('BR', [day], [], state, now), summarizePerformance('BR', [...arrivals, ...departures], [], state, now));
  assert.deepEqual(Object.keys(day.recentEvents[0]).sort(), ['at', 'delaySeconds', 'evidence', 'kind']);
  const later = mergeDailyPerformance(day, [], 'BR', day.day, new Date(now.getTime() + 4 * 3600000));
  assert.equal(later.recentEvents.length, 0);
  assert.equal(later.departures.count, 2);
  assert.equal(later.departures.averageDelayMinutes, 9);
});

test('collector commits counters and dedup IDs atomically, repeated feed samples do not inflate totals', async () => {
  const { collectStationEvents, PERFORMANCE_PREFIX } = await import('../lib/station-performance.js');
  const data = new Map<string, unknown>([[`${PERFORMANCE_PREFIX}state`, state]]);
  const expiries = new Map<string, number>(); let transactions = 0;
  const client = {
    get: async (key: string) => data.get(key) ?? null,
    set: async (key: string, value: unknown) => { data.set(key, value); return 'OK'; },
    hmget: async (key: string, ...fields: string[]) => Object.fromEntries(fields.map(field => [field, (data.get(key) as Record<string, unknown> | undefined)?.[field] ?? null])),
    multi: () => {
      const commands: Array<() => void> = [];
      const transaction = {
        hset: (key: string, fields: Record<string, unknown>) => { commands.push(() => data.set(key, { ...data.get(key) as object, ...fields })); return transaction; },
        expire: (key: string, ttl: number) => { commands.push(() => expiries.set(key, ttl)); return transaction; },
        exec: async () => { transactions++; commands.forEach(command => command()); return []; },
      };
      return transaction;
    },
  } as unknown as Parameters<typeof collectStationEvents>[0];
  await collectStationEvents(client, feed(train()), stations, now);
  await collectStationEvents(client, feed(train()), stations, new Date(now.getTime() + 10000));
  const key = `${PERFORMANCE_PREFIX}daily:2026-12-02`;
  const day = (data.get(key) as Record<string, { arrivals: { count: number } }>).BR;
  assert.equal(day.arrivals.count, 1); assert.equal(transactions, 1);
  assert.equal(expiries.get(key), 35 * 86400);
  assert.equal(expiries.get(`${PERFORMANCE_PREFIX}events:2026-12-02`), 9 * 86400);
});

test('performance reads use one station field per day instead of network-wide raw history', async () => {
  const { readStationDaySummaries, mergeDailyPerformance } = await import('../lib/station-performance.js');
  const fields: string[][] = [];
  const summary = mergeDailyPerformance(null, [event('a', 60)], 'BR', '2026-12-02', now);
  const pipeline = {
    get: (_key: string) => pipeline,
    hmget: (key: string, ...selected: string[]) => { fields.push([key, ...selected]); return pipeline; },
    mget: (..._keys: string[]) => pipeline,
    exec: async () => [state, ...Array.from({ length: 35 }, (_, i) => i === 0 ? { BR: summary } : {}), []],
  };
  const client = { pipeline: () => pipeline } as unknown as Parameters<typeof readStationDaySummaries>[0];
  const value = await readStationDaySummaries(client, 'BR', now);
  assert.equal(fields.length, 35);
  assert.ok(fields.every(([key, ...selected]) => key.includes(':daily:') && selected.length === 1 && selected[0] === 'BR'));
  assert.equal(value.summaries[0].departures.count, 1);
});

test('first rollout bounds backfill reads to one retained day and safely handles an empty day', async () => {
  const { collectStationEvents, PERFORMANCE_PREFIX } = await import('../lib/station-performance.js');
  const reads: string[] = [], writes = new Map<string, unknown>();
  const client = {
    get: async () => null,
    hgetall: async (key: string) => { reads.push(key); return reads.length % 2 ? {} : null; },
    mget: async (...keys: string[]) => keys.map(() => null),
    set: async (key: string, value: unknown) => { writes.set(key, value); return 'OK'; },
    pipeline: () => { throw new Error('Do not batch all retained raw history into one response'); },
  } as unknown as Parameters<typeof collectStationEvents>[0];
  await collectStationEvents(client, feed(), stations, now);
  assert.equal(reads.length, 9);
  assert.equal(new Set(reads).size, 9);
  assert.ok(writes.has(`${PERFORMANCE_PREFIX}state`));
});
