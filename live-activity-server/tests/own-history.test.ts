import assert from "node:assert/strict";
import { test } from "node:test";
import type { ExternalHistory, HistoryAttempt } from "../lib/external-history.js";
import { aggregateOwnHistory, isOntarioHoliday, ownHistoryStale, readOwnHistory, type OwnHistoryStore } from "../lib/own-history.js";
import { historyResponse } from "../lib/station-history-handler.js";
import { trainHistoryKey, type TrainDay, type TrainHistoryDay } from "../lib/train-history.js";

const now = new Date("2026-11-23T20:00:00Z");
const train = (tripNumber: string, lastDelaySeconds: number, extra: Partial<TrainDay> = {}): TrainDay =>
  ({ tripNumber, startTime: "06:34", lineCode: "KI", stationsObserved: 3, lastDelaySeconds, maxDelaySeconds: lastDelaySeconds, ...extra });
const day = (date: string, trains: TrainDay[], usable = true): TrainHistoryDay =>
  ({ version: 1, day: date, generatedAt: `${date}T09:30:00Z`, usable, trains });
const week = (delays: number[], extra: Partial<TrainDay> = {}) => delays.map((d, i) => day(`2026-11-${16 + i}`, [train("3205", d, extra)]));

test("known delays give known figures, and early or cancelled counts are absent", () => {
  const value = aggregateOwnHistory(week([0, 300, 301, 1200, 1801]), now)!;
  const trip = value.trips[0];
  assert.deepEqual([trip.timedTrips, trip.withinFiveMinutes, trip.onTimeCount, trip.late5To15Count, trip.late15To30Count, trip.late30PlusCount], [5, 2, 2, 1, 1, 1]);
  assert.equal(trip.averageDelayMinutes, 12); // 3602 s / 5
  assert.equal(trip.averageOfLateMinutes, 18.3); // 3302 s / 3
  for (const row of [trip, value.lines[0]]) assert.ok(!("earlyCount" in row) && !("cancelledTrips" in row));
  assert.deepEqual([value.from, value.to, value.days, value.lines[0].timedTrips, trip.schedule], ["2026-11-16", "2026-11-20", 5, 5, "M-F"]);
});

test("unusable, current, future and old days add nothing, and four days are not enough", () => {
  const four = week([0, 0, 0, 0]);
  const ignored = [day("2026-11-15", [], false), day("2026-11-21", [train("3205", 9)], false), day("2026-11-23", [train("3205", 9)]),
    day("2026-11-24", [train("3205", 9)]), day("2026-10-20", [train("3205", 9)])];
  assert.equal(aggregateOwnHistory([...four, ...ignored], now), null);
  assert.equal(aggregateOwnHistory([...week([0, 0, 0, 0, 0]), ...ignored], now)!.trips[0].timedTrips, 5);
});

test("weekday and weekend runs stay apart, and platforms are ranked per group", () => {
  const value = aggregateOwnHistory([...["9 & 10", "9 & 10", "7", "9 & 10", undefined].map((platform, i) =>
    day(`2026-11-${16 + i}`, [train("3205", 0, { platform, originCode: "UN", destinationCode: "BE" })])), day("2026-11-21", [train("3205", 0, { platform: "4" })])], now)!;
  const weekdays = value.trips.find(t => t.schedule === "M-F")!;
  assert.deepEqual(weekdays.platform, { mostUsed: "9/10", observations: 3, total: 4 });
  assert.match(weekdays.origin, /Union/);
  assert.deepEqual(value.trips.find(t => t.schedule === "WKEND")!.platform, { mostUsed: "4", observations: 1, total: 1 });
  assert.equal(value.trips.find(t => t.schedule === "WKEND")!.origin, "");
});

test("a holiday joins the weekend only when its trains do", () => {
  const at = new Date("2026-12-29T20:00:00Z");
  const base = [day("2026-12-19", [train("1", 0), train("2", 0)]), day("2026-12-20", [train("1", 0), train("2", 0)]),
    ...["21", "22", "23"].map(d => day(`2026-12-${d}`, [train("1", 0), train("8", 0), train("9", 0)]))];
  const groups = (christmas: TrainDay[]) => aggregateOwnHistory([...base, day("2026-12-25", christmas)], at)!.trips;
  assert.equal(groups([train("1", 0), train("2", 0)]).find(t => t.tripNumber === "2")!.timedTrips, 3);
  const special = groups([train("1", 0), train("8", 0)]);
  assert.equal(special.filter(t => t.schedule === "HOLIDAY").length, 2);
  assert.equal(special.find(t => t.tripNumber === "8" && t.schedule === "M-F")!.timedTrips, 3);
});

test("Ontario holidays", () => {
  for (const d of ["2026-01-01", "2026-02-16", "2026-04-03", "2026-05-18", "2026-07-01", "2026-08-03", "2026-09-07", "2026-10-12", "2026-12-25", "2026-12-26", "2027-03-26", "2027-05-24"]) assert.ok(isOntarioHoliday(d), d);
  for (const d of ["2026-11-11", "2026-11-23", "2026-05-25", "2026-04-06"]) assert.ok(!isOntarioHoliday(d), d);
});

test("the aggregate is cached six hours, and too little history is not cached", async () => {
  const store = new Map<string, unknown>(week([0, 0, 0, 0]).map(d => [trainHistoryKey(d.day), d]));
  let reads = 0, ttl: number | undefined;
  const open = () => ({ get: async (k: string) => store.get(k) ?? null, mget: async (...keys: string[]) => { reads++; assert.equal(keys.length, 30); return keys.map(k => store.get(k) ?? null); },
    set: async (k: string, v: unknown, o?: { ex?: number }) => { store.set(k, v); ttl = o?.ex; return "OK"; } }) as unknown as OwnHistoryStore;
  assert.equal(await readOwnHistory(now, open), null);
  store.set(trainHistoryKey("2026-11-20"), day("2026-11-20", [train("3205", 0)]));
  assert.equal((await readOwnHistory(now, open))!.days, 5);
  assert.equal((await readOwnHistory(now, open))!.days, 5);
  assert.equal(reads, 2);
  assert.equal(ttl, 21600);
  assert.equal(await readOwnHistory(now, () => { throw new Error("down"); }), null);
});

const own = aggregateOwnHistory([...week([0, 60, 0, 400, 0]), day("2026-11-21", [train("1010", 0, { lineCode: "LW" })])], now)!;
const published = (importedAt: string) => ({ version: 1, source: "https://data.gotrain.cc/", importedAt, performanceUpdatedAt: importedAt, platformsUpdatedAt: importedAt,
  from: "2026-10-25", to: "2026-11-22", trips: [], lines: [{ lineCode: "KI" }, { lineCode: "LW" }] }) as unknown as ExternalHistory;
const refused: HistoryAttempt = { status: "refused", attemptedAt: "2026-11-23T19:00:00Z", httpStatus: 403 };
async function respond(query: string, value: ExternalHistory | null, attempt: HistoryAttempt | null, mine = own as typeof own | null, lines: string[] | null = ["KI"]) {
  let asked = false;
  const body = await historyResponse(new URLSearchParams(query), lines, { publisher: async () => ({ value, attempt }), own: async () => { asked = true; return mine; } }, now);
  return { body, asked };
}

test("source order: current publisher, then own, then stale publisher, then unavailable", async () => {
  const current = await respond("own=1", published("2026-11-23T18:00:00Z"), { status: "ok", attemptedAt: "2026-11-23T18:00:00Z" });
  assert.equal(current.body.source, "https://data.gotrain.cc/");
  assert.equal(current.asked, false);
  const { body } = await respond("own=1", null, refused);
  assert.deepEqual([body.available, body.source, body.days, body.status, body.stale], [true, "metrolinx-observations", 6, "ok", false]);
  assert.equal((await respond("own=1", published("2026-11-13T18:00:00Z"), refused)).body.source, "metrolinx-observations");
  const stale = await respond("own=1", published("2026-11-13T18:00:00Z"), refused, null);
  assert.deepEqual([stale.body.source, stale.body.status, "days" in stale.body], ["https://data.gotrain.cc/", "stale", false]);
  assert.deepEqual((await respond("own=1", null, refused, null)).body, { available: false, source: "https://data.gotrain.cc/", lines: [], trips: [], status: "refused", lastAttemptAt: "2026-11-23T19:00:00Z" });
});

test("a client that does not opt in never gets own history", async () => {
  for (const query of ["", "own=0", "own=true", "trip=3205"]) {
    const { body, asked } = await respond(query, null, refused);
    assert.equal(asked, false);
    assert.equal(body.available, false);
  }
});

test("station and trip filters apply to own history", async () => {
  const station = (await respond("own=1", null, refused)).body as unknown as typeof own;
  assert.deepEqual([station.lines.map(l => l.lineCode), station.trips.map(t => t.tripNumber)], [["KI"], ["3205"]]);
  const trip = (await respond("own=1&trip=03205", null, refused, own, null)).body as unknown as typeof own;
  assert.deepEqual([trip.lines.length, trip.trips.map(t => t.tripNumber)], [2, ["3205"]]);
  assert.deepEqual((await respond("own=1", null, refused, own, null)).body.trips, []);
  assert.deepEqual((await respond("own=1&trip=", null, refused)).body.trips, []);
});

test("own history goes stale after two missed days", async () => {
  assert.equal(ownHistoryStale(own, new Date("2026-11-23T20:00:00Z")), false);
  assert.equal(ownHistoryStale(own, new Date("2026-11-24T20:00:00Z")), true);
});
