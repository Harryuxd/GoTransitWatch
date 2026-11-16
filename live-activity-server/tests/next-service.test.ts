import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test, type TestContext } from "node:test";
import { extractNextServiceTrips } from "../lib/go-transit.js";
import { encodeSwiftDate } from "../lib/swift-date.js";
import { refreshTripSnapshot, type GOFeedSources } from "../lib/trip-updater.js";
import type { TripReminderPayload } from "../lib/types.js";

// Captured from GO's live Stop/NextService on 2026-11-12 ~19:26 ET, trimmed.
const fixture = (name: string) =>
  JSON.parse(readFileSync(new URL(`./fixtures/${name}.json`, import.meta.url), "utf8")) as {
    NextService: { Lines: Array<Record<string, unknown>> };
  };
const oakville = () => fixture("nextservice-flat-oakville");

const clock = (hhmm: string) => new Date(`2026-11-12T${hhmm}:00-05:00`);
const toronto = (hhmm: string) => encodeSwiftDate(clock(hhmm));

function at(t: TestContext, hhmm: string) {
  t.mock.timers.enable({ apis: ["Date"], now: clock(hhmm) });
}

function payload(overrides: Partial<TripReminderPayload> = {}): TripReminderPayload {
  return {
    id: "ns", routeLabel: "Oakville → Aldershot", fromCode: "OA", toCode: "AL", fromName: "Oakville", toName: "Aldershot",
    departureDate: toronto("20:00"), arrivalDate: toronto("20:20"), lineName: "Lakeshore West", lineCode: "LW",
    tripNumber: "1031", platformText: null, statusLabel: "On Time", statusDetail: null, stopCodes: ["OA", "BO", "AP", "BU", "AL"],
    ...overrides,
  } as TripReminderPayload;
}

function feeds(nextService: unknown, trains: unknown[] = []): GOFeedSources {
  return {
    nextService: async () => nextService,
    tripSchedule: async () => null,
    activeTrains: async () => ({ Trips: { Trip: trains } }),
    unionDepartures: async () => null,
  };
}

function editRow(data: ReturnType<typeof oakville>, trip: string, fields: Record<string, unknown>) {
  const row = data.NextService.Lines.find(r => r.TripNumber === trip)!;
  Object.assign(row, fields);
  return data;
}

test("current flat NextService rows are extracted and filtered by their own StopCode", () => {
  const union = fixture("nextservice-flat-union");
  assert.deepEqual(extractNextServiceTrips(union).map(r => r.TripNumber), ["1033", "1631", "3033", "3531", "9330"]);
  assert.equal(extractNextServiceTrips(union, "UN").length, 5);
  assert.equal(extractNextServiceTrips(union, "OA").length, 0);
  assert.deepEqual(extractNextServiceTrips(oakville(), "OA").map(r => r.TripNumber), ["1031", "1032", "1033", "1729"]);
});

test("nested NextService trips use the envelope StopCode and inherit the line code", () => {
  const nested = { NextService: { StopCode: "UN", Lines: [
    { LineCode: "LW", Trips: { Trip: [{ TripNumber: "1031", ScheduledDepartureTime: "2026-11-12 19:17:00" }] } },
    { LineCode: "KI", Trip: [{ TripNumber: "3531", LineCode: "GT", ScheduledDepartureTime: "2026-11-12 19:34:00" }] },
  ] } };
  const trips = extractNextServiceTrips(nested, "UN");
  assert.deepEqual(trips.map(r => [r.TripNumber, r.LineCode]), [["1031", "LW"], ["3531", "GT"]]);
  assert.equal(extractNextServiceTrips(nested, "OA").length, 0);
  const unidentified = { NextService: { Lines: nested.NextService.Lines } };
  assert.equal(extractNextServiceTrips(unidentified, "UN").length, 0);
  assert.equal(extractNextServiceTrips(unidentified).length, 2);
});

test("row StopCode wins over the envelope, duplicates collapse, bus stop zeros are ignored", () => {
  const row = { TripNumber: "1031", ScheduledDepartureTime: "2026-11-12 20:00:00" };
  const data = { NextService: { StopCode: "OA", Lines: [{ ...row, StopCode: "BO" }, { ...row, StopCode: "OA" }, { ...row }, { TripNumber: "21711", StopCode: "02300" }] } };
  assert.deepEqual(extractNextServiceTrips(data, "OA").map(r => r.StopCode), ["OA"]);
  assert.deepEqual(extractNextServiceTrips(data, "2300").map(r => r.TripNumber), ["21711"]);
  assert.equal(extractNextServiceTrips(null).length, 0);
});

test("refreshGO takes an exact-match actual platform from flat NextService; 54s late stays on time", async (t) => {
  at(t, "19:40");
  const snap = await refreshTripSnapshot(payload(), null, feeds(oakville()));
  assert.equal(snap.fromPlatformText, "Platform 2");
  assert.equal(snap.fromPlatformConfirmed, true);
  assert.equal(snap.statusLabel, "On Time");
  assert.equal(snap.departureDate, toronto("20:00"));
  assert.equal(snap.hasLiveUpdate, true);
});

test("a scheduled-only NextService platform never replaces a known one", async (t) => {
  at(t, "19:40");
  const data = editRow(oakville(), "1031", { ActualPlatform: "" });
  const kept = await refreshTripSnapshot(payload({ platformText: "Platform 4" }), null, feeds(data));
  assert.equal(kept.fromPlatformText, "Platform 4");
  assert.equal(kept.fromPlatformConfirmed, false);
  const filled = await refreshTripSnapshot(payload(), null, feeds(data));
  assert.equal(filled.fromPlatformText, "Platform 1");
  assert.equal(filled.fromPlatformConfirmed, false);
});

test("NextService delay moves departure and arrival and keeps a late train before departure", async (t) => {
  at(t, "20:02");
  const data = editRow(oakville(), "1031", { ComputedDepartureTime: "2026-11-12 20:04:00" });
  const snap = await refreshTripSnapshot(payload(), null, feeds(data));
  assert.equal(snap.statusLabel, "Delayed");
  assert.equal(snap.statusDetail, "+4m");
  assert.equal(snap.departureDate, toronto("20:04"));
  assert.equal(snap.arrivalDate, toronto("20:24"));
});

test("NextService cancellation wins over its delay and over a staging glance row", async (t) => {
  at(t, "19:40");
  const data = editRow(oakville(), "1031", { DepartureStatus: "C", ComputedDepartureTime: "2026-11-12 20:05:00" });
  const staging = { TripNumber: "1031", LineCode: "LW", AtStationCode: "OA", IsInMotion: false, DelaySeconds: 0 };
  const snap = await refreshTripSnapshot(payload(), null, feeds(data, [staging]));
  assert.equal(snap.statusLabel, "Cancelled");
  assert.equal(snap.statusDetail, null);
});

test("NextService Boarding letter maps to Boarding", async (t) => {
  at(t, "19:58");
  const snap = await refreshTripSnapshot(payload(), null, feeds(editRow(oakville(), "1031", { Status: "B" })));
  assert.equal(snap.statusLabel, "Boarding");
});

test("without a trip number, an ambiguous closest row is not used", async (t) => {
  at(t, "19:26");
  // 1032 (to Union) and 1729 (to Confederation, 78s late) both leave Oakville at 19:30.
  const ambiguous = await refreshTripSnapshot(
    payload({ tripNumber: null, departureDate: toronto("19:30"), arrivalDate: toronto("19:50") }), null, feeds(oakville()));
  assert.equal(ambiguous.statusLabel, "On Time");
  assert.equal(ambiguous.statusDetail, null);
  assert.equal(ambiguous.departureDate, toronto("19:30"));

  // A train that already left must not borrow the next train's time and look pre-departure.
  const gone = await refreshTripSnapshot(
    payload({ tripNumber: null, departureDate: toronto("19:15"), arrivalDate: toronto("19:35") }), null, feeds(oakville()));
  assert.equal(gone.statusLabel, "Live tracking unavailable");
});

test("without a trip number, a unique same-line row at the timetabled minute still matches", async (t) => {
  at(t, "20:45");
  const snap = await refreshTripSnapshot(
    payload({ tripNumber: null, departureDate: toronto("21:00"), arrivalDate: toronto("21:20") }), null,
    feeds(editRow(oakville(), "1033", { ComputedDepartureTime: "2026-11-12 21:03:00" })));
  assert.equal(snap.statusLabel, "Delayed");
  assert.equal(snap.statusDetail, "+3m");
  assert.equal(snap.fromPlatformText, null);
});

test("7428: a cancellation stays put after departure time and after GO drops the row", async (t) => {
  const parked = { TripNumber: "1031", LineCode: "LW", AtStationCode: "OA", PrevStopCode: "OA", IsInMotion: false, DelaySeconds: -285 };
  at(t, "20:05");
  const late = await refreshTripSnapshot(payload(), null, feeds(editRow(oakville(), "1031", { DepartureStatus: "C" }), [parked]));
  assert.equal(late.statusLabel, "Cancelled");
  const previous = { ...late };
  const dropped = { NextService: { Lines: oakville().NextService.Lines.filter(r => r.TripNumber !== "1031") } };
  const after = await refreshTripSnapshot(payload(), previous as never, feeds(dropped, [parked]));
  assert.equal(after.statusLabel, "Cancelled");
  // GO put it back into service: moving away from the origin.
  const running = { ...parked, AtStationCode: null, IsInMotion: true, NextStopCode: "BO" };
  const revived = await refreshTripSnapshot(payload(), previous as never, feeds(dropped, [running]));
  assert.notEqual(revived.statusLabel, "Cancelled");
});

/** Trips 1638 / 1040 (Nov 15): GO never reported these late trains, and the card greyed out. */
test("a timetabled train GO loses after departure falls back to scheduled times", async (t) => {
  at(t, "20:03");
  const snap = await refreshTripSnapshot(payload(), null, feeds({ NextService: { Lines: [] } }));
  assert.equal(snap.statusLabel, "Live tracking unavailable");
  assert.equal(snap.statusDetail, "Scheduled times");
  assert.equal(snap.scheduleFallback, true);
  assert.equal(snap.hasLiveUpdate, false, "still no live position");
  assert.equal(snap.atStationCode, null);
});

test("a train missing from the timetable too stays an unverified ghost, not a schedule fallback", async (t) => {
  at(t, "20:03");
  const ghostFeeds = { ...feeds({ NextService: { Lines: [] } }), tripSchedule: async () => ({ Trips: [] }) };
  const snap = await refreshTripSnapshot(payload(), null, ghostFeeds);
  assert.equal(snap.statusLabel, "Live tracking unavailable");
  assert.equal(snap.statusDetail, null);
  assert.notEqual(snap.scheduleFallback, true);
});
