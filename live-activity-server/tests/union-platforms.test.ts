import assert from "node:assert/strict";
import { test, type TestContext } from "node:test";
import { saveCompletedTrainHistory } from "../lib/station-dashboard.js";
import type { ObservedTrip } from "../lib/station-observations.js";
import { buildTrainHistoryDay, trainHistoryKey, type TrainHistoryDay } from "../lib/train-history.js";
import { collectUnionPlatforms, postedPlatforms, unionPlatformLogKey, unionPlatformsKey, type PlatformStore } from "../lib/union-platforms.js";

process.env.METROLINX_API_KEY ??= "test-key";
const now = new Date("2026-11-23T19:53:30Z"); // 14:53:30 in Toronto
const row = (TripNumber: string, Platform: string, extra: Record<string, unknown> = {}) =>
  ({ TripNumber, Platform, ServiceType: "T", Time: "2026-11-23 15:02:00", ...extra });
const board = (rows: unknown[], TimeStamp = "2026-11-23 14:53:18") => ({ Metadata: { TimeStamp }, AllDepartures: { Trip: rows } });

function fakeStore() {
  const hashes = new Map<string, Record<string, unknown>>();
  let cadence = false, writes = 0;
  const client = {
    set: async (_key: string, _value: unknown, options?: { ex?: number }) => {
      assert.equal(options?.ex, 120);
      if (cadence) return null;
      cadence = true; return "OK";
    },
    hgetall: async (key: string) => hashes.get(key) ?? null,
    hmget: async (key: string, ...fields: string[]) => Object.fromEntries(fields.map(f => [f, hashes.get(key)?.[f] ?? null])),
    hset: async (key: string, value: Record<string, unknown>) => { writes++; hashes.set(key, { ...hashes.get(key), ...value }); return 1; },
    expire: async () => 1,
  } as unknown as PlatformStore;
  return { client, hashes, elapse: () => { cadence = false; }, writes: () => writes };
}
const serve = (t: TestContext, feed: () => unknown) => t.mock.method(globalThis, "fetch", async () =>
  new Response(JSON.stringify(feed()), { status: 200, headers: { "Content-Type": "application/json" } }));

test("only posted train platforms are read, on the service day the train belongs to", () => {
  const days = postedPlatforms(board([row("6521", "9 & 10"), row("01023", "-"), row("7622", "7/8"), row("1", "TBD"), row("2", "5", { ServiceType: "B" }),
    row("3", "4", { Time: null }), row("", "8"), row("1041", "6", { Time: "2026-11-24 00:17:00" }), row("9001", "3", { Time: "2026-11-24 05:10:00" })]), now);
  const platforms = (day: string) => Object.fromEntries(Object.entries(days.get(day) ?? {}).map(([trip, row]) => [trip, row.platform]));
  assert.deepEqual(platforms("2026-11-23"), { "6521": "9 & 10", "7622": "7 & 8", "1041": "6" });
  assert.deepEqual(platforms("2026-11-24"), { "9001": "3" });
  assert.equal(days.get("2026-11-23")!["6521"].departs, "2026-11-23T20:02:00.000Z");
});

test("a stale, undated or malformed board is refused", () => {
  assert.throws(() => postedPlatforms(board([], "2026-11-23 14:40:00"), now), /stale/);
  assert.throws(() => postedPlatforms({ AllDepartures: { Trip: [] } }, now), /stale/);
  assert.throws(() => postedPlatforms({ ...board([]), AllDepartures: {} }, now), /Invalid/);
});

test("9 then 9 & 10 keeps 9 & 10, also after the board drops the train, and repeats write nothing", async t => {
  const store = fakeStore();
  let rows = [row("3205", "9")];
  const calls = serve(t, () => board(rows));
  await collectUnionPlatforms(now, () => store.client);
  await collectUnionPlatforms(now, () => store.client);
  assert.equal(calls.mock.callCount(), 1, "one request per two minutes");
  for (const next of [[row("3205", "9 & 10")], [row("3205", "9 & 10")], [row("3205", "-")], []]) {
    rows = next; store.elapse();
    await collectUnionPlatforms(now, () => store.client);
  }
  assert.deepEqual(store.hashes.get(unionPlatformsKey("2026-11-23")), { "3205": "9 & 10" });
  assert.equal(store.writes(), 4, "two changes, each in the platform and the log");
});

test("posting times are logged once per change, with the scheduled departure", async t => {
  const store = fakeStore();
  let rows = [row("3205", "9")];
  serve(t, () => board(rows));
  const at = (seconds: number) => new Date(now.getTime() + seconds * 1000);
  await collectUnionPlatforms(at(0), () => store.client);
  for (const [seconds, next] of [[10, [row("3205", "9 & 10")]], [20, [row("3205", "-")]], [30, [row("3205", "9 & 10")]]] as const) {
    rows = [...next]; store.elapse();
    await collectUnionPlatforms(at(seconds), () => store.client);
  }
  assert.deepEqual(store.hashes.get(unionPlatformLogKey("2026-11-23")), { "3205": { departs: "2026-11-23T20:02:00.000Z",
    posts: [["2026-11-23T19:53:30.000Z", "9"], ["2026-11-23T19:53:40.000Z", "9 & 10"]] } });
});

test("a platform posted before logging began has no time, and a retried write is not a second post", async t => {
  const store = fakeStore(), key = unionPlatformsKey("2026-11-23"), log = unionPlatformLogKey("2026-11-23");
  store.hashes.set(key, { "3205": 9 });
  serve(t, () => board([row("3205", "11")]));
  await collectUnionPlatforms(now, () => store.client);
  const posts = [["", "9"], ["2026-11-23T19:53:30.000Z", "11"]];
  assert.deepEqual((store.hashes.get(log)!["3205"] as { posts: unknown }).posts, posts);
  store.hashes.set(key, { "3205": 9 }); store.elapse();
  await collectUnionPlatforms(now, () => store.client);
  assert.deepEqual((store.hashes.get(log)!["3205"] as { posts: unknown }).posts, posts);
});

test("the off switch makes no request and opens no store", async t => {
  const calls = serve(t, () => board([]));
  process.env.UNION_PLATFORM_HISTORY = "0";
  try { await collectUnionPlatforms(now, () => { throw new Error("opened"); }); } finally { delete process.env.UNION_PLATFORM_HISTORY; }
  assert.equal(calls.mock.callCount(), 0);
});

test("a failing board or store rejects on its own and is caught by the cron", async t => {
  t.mock.method(globalThis, "fetch", async () => new Response("", { status: 503 }));
  await assert.rejects(collectUnionPlatforms(now, () => fakeStore().client), /HTTP 503/);
  await assert.rejects(collectUnionPlatforms(now, () => { throw new Error("down"); }), /down/);
  const { readFileSync } = await import("node:fs");
  assert.match(readFileSync(new URL("../api/cron/poll.ts", import.meta.url), "utf8"), /waitUntil\(collectUnionPlatforms\(\)\.catch\(/);
});

const DAY = "2026-11-16";
const stop = (stationCode: string, tripNumber: string, startTime = "06:34"): ObservedTrip => ({ stationCode, tripNumber, startTime, serviceDay: DAY,
  lineCode: "KI", samples: [{ at: `${DAY}T1${stationCode === "UN" ? 1 : 2}:00:00Z`, delaySeconds: 0 }] });

test("platforms join their train, and a reused number or unposted train gets none", () => {
  const records = [["3205", "06:34"], ["3207", "07:34"], ["9", "08:00"], ["9", "18:00"]].flatMap(([trip, at]) => [stop("UN", trip, at), stop("BL", trip, at)]);
  const { trains } = buildTrainHistoryDay(records, DAY, now, { "3205": "9 & 10", "9": 4 });
  assert.deepEqual(trains.map(t => [t.tripNumber, t.platform]), [["3205", "9 & 10"], ["3207", undefined], ["9", undefined], ["9", undefined]]);
  assert.equal(buildTrainHistoryDay([stop("UN", "3205"), stop("BL", "3205")], DAY, now, { "3205": 9 }).trains[0].platform, "9");
});

test("the saved day carries the recorded platform", async () => {
  const store = new Map<string, unknown>([["station-dashboard:v1:started-at", "2026-11-10T05:00:18Z"],
    [`station-dashboard:v1:day:${DAY}`, { a: stop("UN", "3205"), b: stop("BL", "3205") }], [unionPlatformsKey(DAY), { "3205": "9 & 10" }]]);
  await saveCompletedTrainHistory({ get: async (k: string) => store.get(k) ?? null, exists: async (k: string) => (store.has(k) ? 1 : 0),
    hgetall: async (k: string) => store.get(k) ?? null, set: async (k: string, v: unknown) => { store.set(k, v); return "OK"; },
  } as unknown as Parameters<typeof saveCompletedTrainHistory>[0], now);
  assert.equal((store.get(trainHistoryKey(DAY)) as TrainHistoryDay).trains[0].platform, "9 & 10");
});
