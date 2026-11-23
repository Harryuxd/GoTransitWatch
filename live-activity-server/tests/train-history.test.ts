import assert from "node:assert/strict";
import { test } from "node:test";
import { saveCompletedTrainHistory } from "../lib/station-dashboard.js";
import { extractStopObservations, mergeObservation, type ObservedTrip, type Station } from "../lib/station-observations.js";
import { buildTrainHistoryDay, buildTrainStopsDay, trainHistoryKey, trainStopsKey, type TrainHistoryDay, type TrainStopsDay } from "../lib/train-history.js";
import { summarizeServiceDay } from "../lib/station-observations.js";
import { unionPlatformLogKey } from "../lib/union-platforms.js";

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

const observe = (extra: Record<string, unknown>) => extractStopObservations(feed(extra), stations, now)[0];

test("early running is kept signed beside the clamped delay, and station figures do not change", () => {
  const early = mergeObservation(null, observe({ DelaySeconds: -120 }));
  assert.deepEqual(early.samples.map(s => [s.delaySeconds, s.signed]), [[0, -120]]);
  const at = (stationCode: string, time: string, delaySeconds: number, signed: number) => ({ ...early, stationCode, samples: [{ at: time, delaySeconds, signed }] });
  const records = [at("BR", "2026-11-09T23:00:00Z", 0, -500), at("BE", "2026-11-09T23:20:00Z", 0, -120)];
  const [day] = buildTrainHistoryDay(records, early.serviceDay).trains;
  assert.deepEqual([day.lastDelaySeconds, day.lastSignedDelaySeconds], [0, -120]);
  const without = records.map(r => ({ ...r, samples: r.samples.map(({ at: time, delaySeconds }) => ({ at: time, delaySeconds })) }));
  const { generatedAt: _a, ...withSigned } = summarizeServiceDay(records, early.serviceDay, now);
  const { generatedAt: _b, ...plain } = summarizeServiceDay(without, early.serviceDay, now);
  assert.deepEqual(withSigned, plain);
  assert.equal("lastSignedDelaySeconds" in buildTrainHistoryDay(without, early.serviceDay).trains[0], false);
});

test("one source reading seen twice keeps its larger delay with the matching signed value", () => {
  const merged = mergeObservation(mergeObservation(null, observe({ DelaySeconds: 40 })), observe({ DelaySeconds: 90 }));
  assert.deepEqual(merged.samples.map(s => [s.delaySeconds, s.signed]), [[90, 90]]);
  const back = mergeObservation(merged, observe({ DelaySeconds: -5 }));
  assert.deepEqual(back.samples.map(s => [s.delaySeconds, s.signed]), [[90, 90]]);
});

test("the most reported car count wins, and repeats, missing or zero do not count", () => {
  const at = (second: number, Cars: unknown) => observe({ Cars, ModifiedDate: `2026-11-09 23:24:${second}` });
  let record = mergeObservation(null, at(30, "12"));
  for (const next of [at(31, "12"), at(32, "10"), at(32, "10"), at(33, "0"), at(34, undefined), at(35, "abc")]) record = mergeObservation(record, next);
  assert.deepEqual(record.cars, { 12: 2, 10: 1 });
  assert.equal(buildTrainHistoryDay([record, { ...record, stationCode: "BE" }], record.serviceDay).trains[0].cars, 12);
  const none = mergeObservation(null, at(30, undefined));
  assert.equal("cars" in none, false);
});

test("per-stop delays are in running order, use first readings, and say when early running is unknown", () => {
  const signed = (code: string, time: string, value: number, later = value) => ({ ...stop(code, []), samples: [
    { at: `${DAY}T${time}Z`, delaySeconds: Math.max(0, value), signed: value }, { at: `${DAY}T23:59:00Z`, delaySeconds: Math.max(0, later), signed: later }] });
  const records = [signed("BL", "11:09:00", 82, 400), signed("UN", "11:00:00", -20)];
  assert.deepEqual([buildTrainStopsDay(records, DAY).trains, buildTrainStopsDay(records, DAY).signed], [{ "KI|3539|23:34": "UN:-20 BL:82" }, true]);
  const old = [stop("UN", [["11:00:00", 0]]), stop("BL", [["11:09:00", 30]])];
  assert.deepEqual([buildTrainStopsDay(old, DAY).trains["KI|3539|23:34"], buildTrainStopsDay(old, DAY).signed], ["UN:0 BL:30", false]);
  assert.deepEqual(buildTrainStopsDay([stop("UN", [["11:00:00", 0]])], DAY).trains, {});
});

test("per-stop days are backfilled beside an already saved history, once, with the platform log", async () => {
  const log = { "3539": { departs: "2026-11-18T11:00:00Z", posts: [["2026-11-18T10:50:00Z", "9"]] } };
  const { store, client } = fakeClient([[`${P}started-at`, "2026-11-10T05:00:18Z"], [`${P}day:2026-11-18`, day("2026-11-18")],
    [trainHistoryKey("2026-11-18"), { keep: true }], [unionPlatformLogKey("2026-11-18"), log], [`${P}day:2026-11-20`, day("2026-11-20")], [trainStopsKey("2026-11-20"), { keep: true }]]);
  assert.deepEqual(await saveCompletedTrainHistory(client, new Date("2026-11-23T19:00:00Z")), ["2026-11-20"]);
  assert.deepEqual(store.get(trainHistoryKey("2026-11-18")), { keep: true });
  assert.deepEqual(store.get(trainStopsKey("2026-11-20")), { keep: true });
  const saved = store.get(trainStopsKey("2026-11-18")) as TrainStopsDay;
  assert.equal(Object.keys(saved.trains).length, 1);
  assert.deepEqual(saved.platformPosts, log);
});
