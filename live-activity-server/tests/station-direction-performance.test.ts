import test from 'node:test';
import assert from 'node:assert/strict';
import { callFromEvent, chooseCall, applyCallChanges, summarizeDirections, collectStationDirections, DIRECTION_PREFIX } from '../lib/station-direction-performance.js';
import { trackStationEvents, type StationEvent } from '../lib/station-performance.js';

const stations = ['UN', 'WR', 'NI'].map(code => ({ code, name: code, lat: 0, lng: 0, lines: ['LW'] }));
const known = new Set(stations.map(s => s.code));
const now = new Date('2026-12-03T15:00:00Z');
const event = (x: Partial<StationEvent> = {}): StationEvent => ({ id: '2026-12-03|3501|09:30|WR|arrival', stationCode: 'WR', tripNumber: '3501', serviceDay: '2026-12-03', kind: 'arrival', at: '2026-12-03T14:59:00Z', sourceAt: '2026-12-03T14:59:00Z', delaySeconds: 0, evidence: 'stopped', destinationCode: 'NI', ...x });
const call = (x: Partial<StationEvent> = {}) => callFromEvent(event(x), known)!;
const feed = () => ({ ServiceataGlance: { Trains: [{ TripNumber: '3501', StartTime: '09:30', AtStationCode: 'WR', FirstStopCode: 'UN', LastStopCode: 'WR', ModifiedDate: '2026-12-03 09:59:00', IsInMotion: false, DelaySeconds: 0 }] } });

test('arrival plus departure is one train with departure timing', () => {
  const arrival = call(), departure = call({ id: '2026-12-03|3501|09:30|WR|departure', kind: 'departure', evidence: 'movement', delaySeconds: 300 });
  assert.equal(arrival.id, departure.id);
  const first = applyCallChanges(null, 'WR', arrival.day, [{ before: null, after: arrival }]);
  const after = chooseCall(arrival, departure);
  const day = applyCallChanges(first, 'WR', arrival.day, [{ before: arrival, after }]);
  assert.equal(day.destinations.NI.count, 1); assert.equal(day.destinations.NI.onTime, 0); assert.equal(day.destinations.NI.late, 1);
  assert.equal(day.destinations.NI.delaySecondsTotal, 300);
  assert.strictEqual(chooseCall(after, arrival), after);
});
test('repeated stopped samples preserve first timing', () => {
  const first = call();
  assert.strictEqual(chooseCall(first, call({ at: '2026-12-03T15:00:00Z', sourceAt: '2026-12-03T15:00:00Z', delaySeconds: 700 })), first);
});
test('zero-padded start times share an identity and departure retains a published destination', () => {
  const arrival = call({ id: '2026-12-03|3501|9:30|WR|arrival' });
  const departure = call({ id: '2026-12-03|3501|09:30|WR|departure', kind: 'departure', evidence: 'movement', destinationCode: undefined });
  assert.equal(arrival.id, departure.id);
  assert.equal(chooseCall(arrival, departure).destinationCode, 'NI');
});
test('unknown destinations are withheld, never inferred as Union', () => {
  const unknown = call({ destinationCode: undefined }); assert.equal(unknown.destinationCode, null);
  const day = applyCallChanges(null, 'WR', unknown.day, [{ before: null, after: unknown }]);
  const value = summarizeDirections('WR', [day], null, stations, now).periods[0];
  assert.deepEqual(value.directions, []); assert.equal(value.unclassified, 1);
});
test('published destination can fill unknown metadata without another count', () => {
  const before = call({ destinationCode: undefined }), after = chooseCall(before, call({ destinationCode: 'UN', delaySeconds: 500 }));
  assert.equal(after.destinationCode, 'UN'); assert.equal(after.delaySeconds, 0);
  const first = applyCallChanges(null, 'WR', before.day, [{ before: null, after: before }]);
  const day = applyCallChanges(first, 'WR', before.day, [{ before, after }]);
  assert.equal(day.destinations.unknown.count, 0); assert.equal(day.destinations.UN.count, 1);
});
test('confirmed cancellation replaces a timing sample and counts once', () => {
  const before = call(), after = chooseCall(before, call({ evidence: 'confirmed-cancellation' }));
  const first = applyCallChanges(null, 'WR', before.day, [{ before: null, after: before }]);
  const day = applyCallChanges(first, 'WR', before.day, [{ before, after }]);
  assert.equal(day.destinations.NI.count, 1); assert.equal(day.destinations.NI.cancelled, 1); assert.equal(day.destinations.NI.timed, 0);
  assert.strictEqual(chooseCall(after, before), after);
});
test('terminal arrivals keep the real destination without a fabricated departure', () => {
  const result = trackStationEvents(feed(), stations, null, now);
  assert.equal(result.events.length, 1); assert.equal(result.events[0].kind, 'arrival'); assert.equal(result.events[0].destinationCode, 'WR');
});
test('periods combine destinations and weighted delays without double counting', () => {
  const first = call({ destinationCode: 'UN' });
  const second = call({ id: '2026-12-02|3503|09:30|WR|arrival', serviceDay: '2026-12-02', destinationCode: 'UN', delaySeconds: 600 });
  const summaries = [applyCallChanges(null, 'WR', first.day, [{ before: null, after: first }]), applyCallChanges(null, 'WR', second.day, [{ before: null, after: second }])];
  const periods = summarizeDirections('WR', summaries, null, stations, now).periods;
  assert.equal(periods[0].directions[0].totals.count, 1); assert.equal(periods[1].directions[0].totals.count, 1);
  assert.equal(periods[2].directions[0].totals.count, 2); assert.equal(periods[2].directions[0].totals.averageDelayMinutes, 5);
  assert.equal(periods[2].observedDays, 2); assert.equal(periods[3].requestedDays, 30);
});
test('invalid station and non-finite delays cannot create calls', () => {
  assert.equal(callFromEvent(event({ stationCode: 'UNKNOWN' }), known), null);
  assert.equal(callFromEvent(event({ delaySeconds: NaN }), known), null);
});
test('migration retry atomically deduplicates retained arrivals and departures', async () => {
  const data = new Map<string, unknown>(); let transactions = 0, failSecond = true;
  const day = '2026-12-02';
  data.set(`station-dashboard:v1:day:${day}`, {
    old: { stationCode: 'WR', tripNumber: '3503', startTime: '09:30', serviceDay: day, originCode: 'UN', destinationCode: 'NI', samples: [{ at: '2026-12-02T14:58:00Z', delaySeconds: 60 }] },
    origin: { stationCode: 'WR', tripNumber: '3504', startTime: '9:31', serviceDay: day, originCode: 'WR', destinationCode: 'UN', samples: [{ at: '2026-12-02T14:59:00Z', delaySeconds: 0 }] },
    unconfirmed: { stationCode: 'WR', tripNumber: '3505', startTime: '9:32', serviceDay: day, originCode: 'WR', destinationCode: 'UN', samples: [{ at: '2026-12-02T14:59:00Z', delaySeconds: 0 }] },
  });
  data.set(`station-performance:v1:events:${day}`, {
    old: event({ id: `${day}|3503|09:30|WR|departure`, tripNumber: '3503', serviceDay: day, kind: 'departure', evidence: 'movement', at: '2026-12-02T14:59:00Z', sourceAt: '2026-12-02T14:59:00Z', delaySeconds: 300, destinationCode: undefined }),
    origin: event({ id: `${day}|3504|09:31|WR|departure`, tripNumber: '3504', serviceDay: day, kind: 'departure', evidence: 'movement', at: '2026-12-02T14:59:00Z', sourceAt: '2026-12-02T14:59:00Z', destinationCode: undefined }),
  });
  const client = {
    get: async (key: string) => data.get(key) ?? null,
    set: async (key: string, value: unknown, options?: { nx?: boolean }) => {
      if (options?.nx && data.has(key)) return null;
      data.set(key, value); return 'OK';
    },
    hgetall: async (key: string) => data.get(key) ?? {},
    hmget: async (key: string, ...fields: string[]) => Object.fromEntries(fields.map(f => [f, (data.get(key) as Record<string, unknown> | undefined)?.[f] ?? null])),
    multi: () => {
      const commands: Array<() => void> = [];
      const multi = {
        hset: (key: string, fields: Record<string, unknown>) => { commands.push(() => data.set(key, { ...data.get(key) as object, ...fields })); return multi; },
        expire: (_key: string, _ttl: number) => multi,
        exec: async () => { transactions++; if (failSecond && transactions === 2) throw new Error('interrupted'); commands.forEach(f => f()); return []; },
      }; return multi;
    },
  } as unknown as Parameters<typeof collectStationDirections>[0];
  await assert.rejects(collectStationDirections(client, feed(), stations, now));
  assert.equal(data.has(`${DIRECTION_PREFIX}state`), false);
  await collectStationDirections(client, feed(), stations, now);
  assert.equal(transactions, 2, 'Another instance must wait for the migration lease');
  data.delete(`${DIRECTION_PREFIX}migration`); // Lease expiry after the interrupted initializer.
  failSecond = false;
  await collectStationDirections(client, feed(), stations, now);
  await collectStationDirections(client, feed(), stations, new Date(now.getTime() + 10000));
  const yesterday = (data.get(`${DIRECTION_PREFIX}daily:${day}`) as Record<string, { destinations: Record<string, { count: number; late: number }> }>).WR;
  assert.equal(yesterday.destinations.NI.count, 1); assert.equal(yesterday.destinations.NI.late, 1);
  assert.equal(yesterday.destinations.UN.count, 1);
  const today = (data.get(`${DIRECTION_PREFIX}daily:2026-12-03`) as Record<string, { destinations: Record<string, { count: number }> }>).WR;
  assert.equal(today.destinations.WR.count, 1); assert.equal(data.has(`${DIRECTION_PREFIX}state`), true);
});
