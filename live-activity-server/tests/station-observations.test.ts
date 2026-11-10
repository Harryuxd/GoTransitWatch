import assert from "node:assert/strict";
import { test } from "node:test";
import { extractStopObservations, mergeObservation, observationKey, observationServiceDay, stationHistory, stationHistoryDaily, stationLive, type Station } from "../lib/station-observations.js";
import { parseStationDepartures } from "../lib/station-dashboard.js";

const stations: Station[] = [{ code: "BR", name: "Brampton GO", lat: 43.68, lng: -79.76, lines: ["KI"] }];
const now = new Date("2026-11-10T04:25:00Z");
const train = (overrides: Record<string, unknown> = {}) => ({ TripNumber: "3539", StartTime: "23:34", AtStationCode: "BR",
  IsInMotion: false, ModifiedDate: "2026-11-09 23:24:32", DelaySeconds: 180, ...overrides });
const feed = (...trains: unknown[]) => ({ ServiceataGlance: { Trains: trains } });

test("repeated source samples count as one observed trip, not multiple delayed trains", () => {
  const first = extractStopObservations(feed(train()), stations, now)[0];
  const next = extractStopObservations(feed(train({ ModifiedDate: "2026-11-09 23:24:50", DelaySeconds: 240 })), stations, now)[0];
  let record = mergeObservation(null, first);
  record = mergeObservation(record, first);
  record = mergeObservation(record, next);
  assert.equal(record.samples.length, 2);
  assert.equal(observationKey(first), observationKey(next));
  assert.deepEqual(stationHistory([record], "BR", now), { observedTrips: 1, delayedTrips: 1, averageDelayMinutes: 4, days: 7 });
});

test("distinct trips and service days remain separate observations", () => {
  const rows = extractStopObservations(feed(train(), train({ TripNumber: "3541", DelaySeconds: 0 })), stations, now);
  assert.equal(rows.length, 2);
  assert.notEqual(observationKey(rows[0]), observationKey(rows[1]));
  assert.notEqual(observationKey(rows[0]), observationKey({ ...rows[0], serviceDay: "2026-11-08" }));
  assert.deepEqual(stationLive(rows, "BR", now), { trains: 2, delayed: 1, maxDelayMinutes: 3, updatedAt: "2026-11-10T04:24:32.000Z" });
});

test("negative early-staging delay is clamped to zero", () => {
  const row = extractStopObservations(feed(train({ DelaySeconds: -569 })), stations, now)[0];
  assert.equal(row.delaySeconds, 0);
  assert.equal(stationHistory([mergeObservation(null, row)], "BR", now).delayedTrips, 0);
});

test("stale, future, unknown, moving and malformed source rows never create station observations", () => {
  for (const overrides of [
    { ModifiedDate: "2026-11-09 23:20:00" }, { ModifiedDate: "2026-11-09 23:27:00" },
    { ModifiedDate: "23:24:32" }, { AtStationCode: "JOHN" }, { IsInMotion: true },
    { IsInMotion: null }, { DelaySeconds: NaN }, { DelaySeconds: "180" }, { StartTime: "" },
  ]) assert.deepEqual(extractStopObservations(feed(train(overrides)), stations, now), []);
  assert.equal(extractStopObservations(feed(train({ ModifiedDate: "2026-11-09 23:22:00" })), stations, now).length, 1);
});

test("Toronto service day holds after midnight and changes at 04:00, including DST weekends", () => {
  assert.equal(observationServiceDay(new Date("2026-11-10T05:30:00Z")), "2026-11-09");
  assert.equal(observationServiceDay(new Date("2026-11-10T09:00:00Z")), "2026-11-10");
  assert.equal(observationServiceDay(new Date("2026-11-01T06:30:00Z")), "2026-10-31");
});

test("seven-day history uses exact observation times, not a stale maximum from outside the window", () => {
  const sample = extractStopObservations(feed(train()), stations, now)[0];
  const cutoff = now.getTime() - 7 * 86400000;
  const record = { ...mergeObservation(null, sample), samples: [
    { at: new Date(cutoff - 1).toISOString(), delaySeconds: 1800 },
    { at: new Date(cutoff).toISOString(), delaySeconds: 120 },
  ] };
  assert.deepEqual(stationHistory([record], "BR", now), { observedTrips: 1, delayedTrips: 0, averageDelayMinutes: 2, days: 7 });
  assert.equal(stationHistory([record], "BR", new Date(now.getTime() + 1)).observedTrips, 0);
});

test("a station with no valid observations remains unknown rather than on time", () => {
  assert.deepEqual(stationHistory([], "BR", now), { observedTrips: 0, delayedTrips: 0, averageDelayMinutes: null, days: 7 });
  assert.deepEqual(stationLive([], "BR", now), { trains: 0, delayed: 0, maxDelayMinutes: null, updatedAt: null });
});

test("current flat NextService shape preserves overnight schedule and unconfirmed scheduled platform", () => {
  const departures = parseStationDepartures({ NextService: { Lines: [{ TripNumber: "3539", LineCode: "GT",
    DirectionName: "GT - Mount Pleasant GO", ScheduledDepartureTime: "2026-11-10 00:19:00",
    ComputedDepartureTime: "2026-11-10 00:13:00", DepartureStatus: "E", ScheduledPlatform: "2", ActualPlatform: "" }] } }, now);
  assert.equal(departures[0].lineCode, "KI");
  assert.equal(departures[0].scheduledAt, "2026-11-10T05:19:00.000Z");
  assert.equal(departures[0].expectedAt, departures[0].scheduledAt);
  assert.equal(departures[0].platform, "2");
  assert.equal(departures[0].platformConfirmed, false);
});

test("nested NextService shape retains late prediction and assigned platform", () => {
  const departures = parseStationDepartures({ NextService: { Lines: [{ Trips: { Trip: [{ TripNumber: "3539", LineCode: "GT",
    ScheduledDepartureTime: "2026-11-10 00:19:00", ComputedDepartureTime: "2026-11-10 00:24:00",
    DepartureStatus: "D", ActualPlatform: "5/6" }] } }] } }, now);
  assert.equal(departures[0].status, "Delayed");
  assert.equal(departures[0].expectedAt, "2026-11-10T05:24:00.000Z");
  assert.equal(departures[0].platformConfirmed, true);
});

test("public GET has no rider information and rejects unsupported methods and stations", async (t) => {
  const oldURL = process.env.UPSTASH_REDIS_REST_URL, oldToken = process.env.UPSTASH_REDIS_REST_TOKEN;
  t.after(() => {
    if (oldURL === undefined) delete process.env.UPSTASH_REDIS_REST_URL; else process.env.UPSTASH_REDIS_REST_URL = oldURL;
    if (oldToken === undefined) delete process.env.UPSTASH_REDIS_REST_TOKEN; else process.env.UPSTASH_REDIS_REST_TOKEN = oldToken;
  });
  delete process.env.UPSTASH_REDIS_REST_URL;
  delete process.env.UPSTASH_REDIS_REST_TOKEN;
  const { default: handler } = await import("../api/stations/index.js");
  const response = () => ({ statusCode: 0, headers: {} as Record<string, string>, body: "",
    setHeader(key: string, value: string) { this.headers[key] = value; }, end(value?: string) { this.body = value ?? ""; } });
  const req = (method: string, url: string) => ({ method, url });
  const good = response();
  await handler(req("GET", "/api/stations") as never, good as never);
  assert.equal(good.statusCode, 200);
  const data = JSON.parse(good.body);
  assert.equal(data.stale, true);
  assert.ok(data.stations.length > 50);
  assert.doesNotMatch(good.body, /pushToken|installationID|diagnostics|reportID|sessionID/);
  const bad = response();
  await handler(req("GET", "/api/stations?code=not-real") as never, bad as never);
  assert.equal(bad.statusCode, 404);
  const post = response();
  await handler(req("POST", "/api/stations") as never, post as never);
  assert.equal(post.statusCode, 405);
});

test("dashboard cache bounds Redis reads, expires freshness, and never crosses store configuration", async (t) => {
  const oldURL = process.env.UPSTASH_REDIS_REST_URL, oldToken = process.env.UPSTASH_REDIS_REST_TOKEN;
  t.after(() => {
    if (oldURL === undefined) delete process.env.UPSTASH_REDIS_REST_URL; else process.env.UPSTASH_REDIS_REST_URL = oldURL;
    if (oldToken === undefined) delete process.env.UPSTASH_REDIS_REST_TOKEN; else process.env.UPSTASH_REDIS_REST_TOKEN = oldToken;
  });
  process.env.UPSTASH_REDIS_REST_URL = "https://station-cache-test.invalid";
  process.env.UPSTASH_REDIS_REST_TOKEN = "unit-test-only";
  let reads = 0;
  const snapshot = { updatedAt: new Date(now.getTime() - 179_000).toISOString(), observations: [], alerts: [] };
  t.mock.method(globalThis, "fetch", async (_url: unknown, options: { body: string }) => {
    reads += 1;
    const commands = JSON.parse(options.body) as string[] | string[][];
    const resultFor = (command: string[]) => ({ result: command[0].toLowerCase() === "hgetall" ? [] :
      command[1].endsWith("snapshot") ? JSON.stringify(snapshot) : null });
    const payload = Array.isArray(commands[0]) ? (commands as string[][]).map(resultFor) : resultFor(commands as string[]);
    return new Response(JSON.stringify(payload), { status: 200, headers: { "Content-Type": "application/json" } });
  });
  const { readStationDashboard } = await import("../lib/station-dashboard.js");
  const first = await readStationDashboard(now);
  assert.equal(first.stale, false);
  const before = reads;
  await readStationDashboard(new Date(now.getTime() + 1000));
  assert.equal(reads, before);
  const expired = await readStationDashboard(new Date(now.getTime() + 16_000));
  assert.ok(reads > before);
  assert.equal(expired.stale, true);
  delete process.env.UPSTASH_REDIS_REST_URL;
  delete process.env.UPSTASH_REDIS_REST_TOKEN;
  const unconfigured = await readStationDashboard(new Date(now.getTime() + 17_000));
  assert.equal(unconfigured.updatedAt, null);
  assert.equal(unconfigured.stale, true);
});


test("daily history returns seven ascending GO service days with unknown empty values", () => {
  const daily = stationHistoryDaily([], "BR", new Date("2026-11-10T05:30:00Z"));
  assert.equal(daily.length, 7);
  assert.deepEqual(daily.map(day => day.day), ["2026-11-03", "2026-11-04", "2026-11-05", "2026-11-06", "2026-11-07", "2026-11-08", "2026-11-09"]);
  assert.ok(daily.every(day => day.observedTrips === 0 && day.delayedTrips === 0 && day.averageDelayMinutes === null));
});

test("daily history deduplicates trips and samples and uses each trip's maximum delay", () => {
  const sample = extractStopObservations(feed(train()), stations, now)[0];
  const first = mergeObservation(null, sample);
  const repeated = mergeObservation(first, { ...sample, observedAt: "2026-11-10T04:24:50.000Z", delaySeconds: 300 });
  const second = mergeObservation(null, { ...sample, tripNumber: "3541", delaySeconds: 60 });
  const otherStation = { ...repeated, stationCode: "UN" };
  const last = stationHistoryDaily([first, repeated, second, otherStation], "BR", now).at(-1)!;
  assert.deepEqual(last, { day: "2026-11-09", observedTrips: 2, delayedTrips: 1, averageDelayMinutes: 3 });
});

test("daily history after midnight belongs to previous GO service day until 04:00", () => {
  const sample = { stationCode: "BR", tripNumber: "3539", startTime: "23:34", serviceDay: "2026-11-09",
    observedAt: "2026-11-10T05:30:00.000Z", delaySeconds: 180 };
  const records = [mergeObservation(null, sample)];
  const before = stationHistoryDaily(records, "BR", new Date("2026-11-10T08:59:59Z"));
  assert.deepEqual(before.at(-1), { day: "2026-11-09", observedTrips: 1, delayedTrips: 1, averageDelayMinutes: 3 });
  const after = stationHistoryDaily(records, "BR", new Date("2026-11-10T09:00:00Z"));
  assert.equal(after.at(-1)?.day, "2026-11-10");
  assert.equal(after.at(-1)?.averageDelayMinutes, null);
  assert.equal(after.at(-2)?.observedTrips, 1);
});

test("daily history keeps civil dates consecutive across spring and fall DST changes", () => {
  for (const [instant, end] of [["2026-03-09T08:00:00Z", "2026-03-09"], ["2026-11-02T09:00:00Z", "2026-11-02"]]) {
    const days = stationHistoryDaily([], "BR", new Date(instant)).map(day => day.day);
    assert.equal(days.at(-1), end);
    assert.equal(new Set(days).size, 7);
    for (let i = 1; i < days.length; i++) assert.equal(Date.parse(days[i]) - Date.parse(days[i - 1]), 86400000);
  }
});

test("daily history excludes future and expired samples within an otherwise eligible record", () => {
  const sample = extractStopObservations(feed(train()), stations, now)[0];
  const record = { ...mergeObservation(null, sample), samples: [
    { at: "2026-11-01T04:24:32.000Z", delaySeconds: 1800 },
    { at: "2026-11-10T04:24:32.000Z", delaySeconds: 60 },
    { at: "2026-11-10T04:26:32.000Z", delaySeconds: 3600 },
  ] };
  assert.deepEqual(stationHistoryDaily([record], "BR", now).at(-1),
    { day: "2026-11-09", observedTrips: 1, delayedTrips: 0, averageDelayMinutes: 1 });
});
