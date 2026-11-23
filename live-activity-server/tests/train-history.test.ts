import assert from "node:assert/strict";
import { test } from "node:test";
import { saveCompletedTrainHistory } from "../lib/station-dashboard.js";
import { extractStopObservations, mergeObservation, type ObservedTrip, type Station } from "../lib/station-observations.js";
import { buildTrainHistoryDay, trainHistoryKey, type TrainHistoryDay } from "../lib/train-history.js";

const DAY = "2026-11-16";
const stop = (stationCode: string, samples: Array<[string, number]>, overrides: Partial<ObservedTrip> = {}): ObservedTrip => ({
  stationCode, tripNumber: "3539", startTime: "23:34", serviceDay: DAY, lineCode: "KI",
  samples: samples.map(([at, delaySeconds]) => ({ at: `${DAY}T${at}Z`, delaySeconds })), ...overrides,
});

test("a train's delay is its first reading at the last station seen, not time spent sitting there", () => {
  const { usable, trains } = buildTrainHistoryDay([
    stop("BR", [["11:30:00", 400], ["11:31:00", 460]]),
    stop("UN", [["11:00:00", 0]]),
    stop("BE", [["12:00:00", 200], ["12:10:00", 900]]),
  ], DAY);
  assert.equal(usable, true);
  assert.deepEqual(trains, [{ tripNumber: "3539", startTime: "23:34", lineCode: "KI", stationsObserved: 3, lastDelaySeconds: 200, maxDelaySeconds: 900 }]);
});

test("single-station, unknown-line and other-day trains are left out, and an empty day is unusable", () => {
  const history = buildTrainHistoryDay([
    stop("UN", [["11:00:00", 0]]),
    stop("UN", [["11:00:00", 0]], { tripNumber: "1", lineCode: undefined }), stop("BL", [["11:09:00", 0]], { tripNumber: "1", lineCode: undefined }),
    stop("UN", [["11:00:00", 0]], { tripNumber: "2", serviceDay: "2026-11-17" }), stop("BL", [["11:09:00", 0]], { tripNumber: "2", serviceDay: "2026-11-17" }),
  ], DAY);
  assert.deepEqual(history.trains, []);
  assert.equal(history.usable, false);
  assert.equal(buildTrainHistoryDay([], DAY).usable, false);
});

test("a number reused at another start time is a separate train", () => {
  const rows = ["06:00", "18:00"].flatMap(startTime => ["UN", "BL"].map((code, i) => stop(code, [[`1${i}:00:00`, 60]], { startTime })));
  assert.deepEqual(buildTrainHistoryDay(rows, DAY).trains.map(t => t.startTime), ["06:00", "18:00"]);
});

const stations: Station[] = ["BR", "BE", "UN"].map(code => ({ code, name: code, lat: 43, lng: -79, lines: ["KI"] }));
const now = new Date("2026-11-10T04:25:00Z");
const feed = (extra: Record<string, unknown>) => ({ ServiceataGlance: { Trains: [{ TripNumber: "3539", StartTime: "23:34", AtStationCode: "BR",
  LineCode: "GT", IsInMotion: false, ModifiedDate: "2026-11-09 23:24:32", DelaySeconds: 240, ...extra }] } });

test("origin and destination are kept when the feed gives known stops, and absent otherwise", () => {
  const withStops = mergeObservation(null, extractStopObservations(feed({ FirstStopCode: "UN", LastStopCode: "BR" }), stations, now)[0]);
  assert.equal(withStops.originCode, "UN");
  assert.equal(withStops.destinationCode, "BR");
  const without = mergeObservation(null, extractStopObservations(feed({ LastStopCode: "ZZZ" }), stations, now)[0]);
  assert.equal("originCode" in without || "destinationCode" in without, false);
  const later = mergeObservation(withStops, extractStopObservations(feed({ ModifiedDate: "2026-11-09 23:24:50" }), stations, now)[0]);
  assert.equal(later.originCode, "UN");
  assert.equal(buildTrainHistoryDay([withStops, { ...withStops, stationCode: "BE" }], withStops.serviceDay).trains[0].destinationCode, "BR");
});

function fakeClient(entries: Array<[string, unknown]>) {
  const store = new Map<string, unknown>(entries);
  const client = {
    get: async (key: string) => store.get(key) ?? null,
    exists: async (key: string) => (store.has(key) ? 1 : 0),
    hgetall: async (key: string) => store.get(key) ?? null,
    set: async (key: string, value: unknown, options?: { nx?: boolean }) => {
      if (options?.nx && store.has(key)) return null;
      store.set(key, value); return "OK";
    },
  } as unknown as Parameters<typeof saveCompletedTrainHistory>[0];
  return { store, client };
}
const P = "station-dashboard:v1:";
const day = (date: string) => ({ a: { ...stop("UN", [["11:00:00", 0]]), serviceDay: date }, b: { ...stop("BL", [["11:09:00", 30]]), serviceDay: date } });

test("completed days are backfilled once, today is left alone and a saved day is never rewritten", async () => {
  const { store, client } = fakeClient([
    [`${P}started-at`, "2026-11-10T05:00:18Z"],
    [`${P}day:2026-11-18`, day("2026-11-18")], [`${P}day:2026-11-20`, day("2026-11-20")], [`${P}day:2026-11-23`, day("2026-11-23")],
    [trainHistoryKey("2026-11-20"), { keep: true }],
  ]);
  const at = new Date("2026-11-23T19:00:00Z");
  assert.deepEqual(await saveCompletedTrainHistory(client, at), ["2026-11-18"]);
  assert.equal((store.get(trainHistoryKey("2026-11-18")) as TrainHistoryDay).trains.length, 1);
  assert.deepEqual(store.get(trainHistoryKey("2026-11-20")), { keep: true });
  assert.equal(store.has(trainHistoryKey("2026-11-23")), false);
  assert.equal(store.has(trainHistoryKey("2026-11-19")), false);
  assert.deepEqual(await saveCompletedTrainHistory(client, at), []);
});

test("a scheduled day with no observations is saved unusable and warned about", async t => {
  const warn = t.mock.method(console, "warn", () => {});
  const { store, client } = fakeClient([[`${P}started-at`, "2026-11-10T05:00:18Z"],
    [`${P}schedule:2026-11-21`, { stations: { UN: { times: [1], lines: { LW: 1 } } } }],
    [`${P}schedule:2026-11-22`, { stations: { UN: { times: [], lines: {} } } }]]);
  assert.deepEqual(await saveCompletedTrainHistory(client, new Date("2026-11-23T19:00:00Z")), ["2026-11-21"]);
  assert.equal((store.get(trainHistoryKey("2026-11-21")) as TrainHistoryDay).usable, false);
  assert.equal(warn.mock.callCount(), 1);
  assert.match(String(warn.mock.calls[0].arguments[0]), /2026-11-21/);
});
