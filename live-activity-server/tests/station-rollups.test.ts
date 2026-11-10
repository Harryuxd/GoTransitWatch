import assert from "node:assert/strict";
import { test } from "node:test";
import { extractStopObservations, mergeObservation, summarizeServiceDay, type ObservedTrip, type Station } from "../lib/station-observations.js";
import { rollupCompletedDays } from "../lib/station-dashboard.js";

const stations: Station[] = [
  { code: "BR", name: "Brampton GO", lat: 43.68, lng: -79.76, lines: ["KI"] },
  { code: "BE", name: "Bramalea GO", lat: 43.72, lng: -79.69, lines: ["KI"] },
];
const now = new Date("2026-11-10T04:25:00Z");
const train = (overrides: Record<string, unknown> = {}) => ({ TripNumber: "3539", StartTime: "23:34", AtStationCode: "BR", LineCode: "GT",
  IsInMotion: false, ModifiedDate: "2026-11-09 23:24:32", DelaySeconds: 240, ...overrides });
const record = (overrides: Record<string, unknown> = {}): ObservedTrip =>
  mergeObservation(null, extractStopObservations({ ServiceataGlance: { Trains: [train(overrides)] } }, stations, now)[0]);

test("observations keep GO's line, mapping the feed's GT to Kitchener and dropping unknown codes", () => {
  assert.equal(record().lineCode, "KI");
  assert.equal(record({ LineCode: "ZZ" }).lineCode, undefined);
});

test("a trip seen at two stations counts once per station and once for its line", () => {
  const day = record().serviceDay;
  const rows = [record(), record({ AtStationCode: "BE", DelaySeconds: 420 }), record({ TripNumber: "3541", StartTime: "23:50", DelaySeconds: 0 })];
  const rollup = summarizeServiceDay(rows, day, now);
  assert.deepEqual(rollup.stations.BR, { trips: 2, delayed: 1, totalDelaySeconds: 240, maxDelaySeconds: 240 });
  assert.deepEqual(rollup.stations.BE, { trips: 1, delayed: 1, totalDelaySeconds: 420, maxDelaySeconds: 420 });
  assert.deepEqual(rollup.lines.KI, { trips: 2, delayed: 1, totalDelaySeconds: 420, maxDelaySeconds: 420 });
  assert.deepEqual(rollup.trips["3539"], { startTime: "23:34", lineCode: "KI", stationsObserved: 2, maxDelaySeconds: 420 });
  assert.equal(summarizeServiceDay(rows, "2026-01-01", now).trips["3539"], undefined);
});

test("rollups cover only completed days since collection began and never overwrite", async () => {
  const store = new Map<string, unknown>([
    ["station-dashboard:v1:started-at", "2026-11-08T15:00:00Z"],
    ["station-dashboard:v1:day:2026-11-08", { a: record() }],
    ["station-dashboard:v1:rollup:2026-11-09", { version: 1, day: "2026-11-09", keep: true }],
  ]);
  const client = {
    get: async (key: string) => store.get(key) ?? null,
    exists: async (key: string) => (store.has(key) ? 1 : 0),
    hgetall: async (key: string) => store.get(key) ?? null,
    set: async (key: string, value: unknown, options?: { nx?: boolean }) => {
      if (options?.nx && store.has(key)) return null;
      store.set(key, value); return "OK";
    },
  } as unknown as Parameters<typeof rollupCompletedDays>[0];
  const original = console.log; console.log = () => {};
  try {
    const later = new Date("2026-11-10T17:00:00Z");
    assert.deepEqual(await rollupCompletedDays(client, later), ["2026-11-08"]);
    assert.equal((store.get("station-dashboard:v1:rollup:2026-11-09") as { keep?: boolean }).keep, true);
    assert.equal(store.has("station-dashboard:v1:rollup:2026-11-10"), false);
    assert.equal(store.has("station-dashboard:v1:rollup:2026-11-07"), false);
    assert.deepEqual(await rollupCompletedDays(client, later), []);
  } finally { console.log = original; }
});
