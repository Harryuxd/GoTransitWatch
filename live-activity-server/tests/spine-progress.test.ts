import assert from "node:assert/strict";
import { test } from "node:test";
import { buildContentState } from "../lib/trip-updater.js";
import { attentionUpdate } from "../lib/attention-policy.js";
import { rideInProgress } from "../lib/push-policy.js";
import { nowSwiftDate } from "../lib/swift-date.js";
import type { ContentState, TripReminderPayload, TripSnapshot } from "../lib/types.js";

process.env.METROLINX_API_KEY ??= "test-key";

const spine = ["BR", "BE", "MA", "WE", "MD", "BL", "UN"];
const now = nowSwiftDate();

const payload: TripReminderPayload = {
  id: "3824", routeLabel: "Brampton → Union", fromCode: "BR", toCode: "UN",
  fromName: "Brampton", toName: "Union Station", departureDate: now - 20 * 60, arrivalDate: now + 20 * 60,
  lineName: "Kitchener", lineCode: "KI", tripNumber: "3824", platformText: null,
  statusLabel: "On Time", statusDetail: null, mode: "train", stopCodes: spine,
};

function snapshot(overrides: Partial<TripSnapshot>): TripSnapshot {
  return {
    departureDate: payload.departureDate, arrivalDate: payload.arrivalDate,
    statusLabel: "Delayed", statusDetail: "+2m", fromPlatformText: null, toPlatformText: null,
    stopPlatforms: {}, isInMotion: true, atStationCode: null, atStationName: null,
    prevStopCode: null, nextStopCode: null, corridorStopCodes: spine, ...overrides,
  };
}

test("a delayed train between stations stays past its origin (trip 3824, Oct 20)", () => {
  const state = buildContentState(snapshot({ prevStopCode: "WE", nextStopCode: "MD" }), payload, "tracking", 2);
  assert.equal(state.lastPassedIndex, 3);
});

test("once past the origin, a poll with no position never snaps back before it", () => {
  const state = buildContentState(snapshot({}), payload, "tracking", 3);
  assert.equal(state.lastPassedIndex, 3);
});

test("a train still approaching the origin isn't marked departed", () => {
  const early = { ...payload, departureDate: now + 10 * 60, arrivalDate: now + 50 * 60 };
  const state = buildContentState(
    snapshot({ departureDate: early.departureDate, arrivalDate: early.arrivalDate, statusLabel: "On Time", prevStopCode: "MA" }),
    early, "tracking", -1
  );
  assert.equal(state.lastPassedIndex, -1);
});

test("stop-by-stop alerts follow their own toggle, not milestones", () => {
  const previous = buildContentState(snapshot({ prevStopCode: "MA", nextStopCode: "WE" }), payload, "tracking", 2);
  const next: ContentState = { ...previous, isInMotion: true };
  const off = attentionUpdate(previous, next, payload, { delay: 2 }, now,
    { platforms: true, delays: true, milestones: true, stopAnnouncements: false });
  assert.equal(off.alert, undefined);
  const legacy = attentionUpdate(previous, next, payload, { delay: 2 }, now,
    { platforms: true, delays: true, milestones: true });
  assert.match(legacy.alert?.title ?? "", /Approaching/);
});

test("stopping at an intermediate stop doesn't alert; only the approach does", () => {
  const previous = buildContentState(snapshot({ prevStopCode: "MA", nextStopCode: "WE" }), payload, "tracking", 2);
  const stopped: ContentState = { ...previous, atStationCode: "WE", isInMotion: false, lastPassedIndex: 2 };
  assert.equal(attentionUpdate(previous, stopped, payload, { delay: 2, approachingStops: ["WE"] }, now).alert, undefined);
});

test("with no position from GO, an express run still moves on by the timetable (trip 3975, Oct 20)", () => {
  const express: TripReminderPayload = {
    ...payload, id: "3975", fromCode: "UN", toCode: "BR", stopCodes: ["UN", "BE", "BR"],
    departureDate: now - 18 * 60, arrivalDate: now + 17 * 60,
  };
  const quiet = snapshot({
    departureDate: express.departureDate, arrivalDate: express.arrivalDate,
    corridorStopCodes: ["UN", "BE", "BR"], prevStopCode: "UN", isInMotion: null,
  });
  assert.equal(buildContentState(quiet, express, "tracking", 0).lastPassedIndex, 1);
});

test("every push during the ride is high priority; before departure it isn't", () => {
  const nowMs = (now + 978_307_200) * 1000;
  assert.equal(rideInProgress({ departureDate: now - 60, arrivalDate: now + 600 }, nowMs), true);
  assert.equal(rideInProgress({ departureDate: now + 300, arrivalDate: now + 1800 }, nowMs), false);
  assert.equal(rideInProgress({ departureDate: now - 1800, arrivalDate: now - 300 }, nowMs), false);
});

test("Nov 13 QA (1007): moving at Union right at departure is still dwelling, not departed", () => {
  const trip = { ...payload, fromCode: "UN", toCode: "AL", stopCodes: ["UN", "EX", "MI", "AL"],
    departureDate: now - 36, arrivalDate: now + 4200 };
  const next = buildContentState(snapshot({ departureDate: trip.departureDate, arrivalDate: trip.arrivalDate,
    corridorStopCodes: trip.stopCodes, atStationCode: "UN", prevStopCode: "UN", nextStopCode: null,
    statusDetail: "+1m", trainDistanceToOriginKm: 0 }), trip, "tracking");
  assert.equal(next.lastPassedIndex, -1);
});

test("Nov 13 QA (9021): moving a minute short of the stop at departure time is not departed", () => {
  const trip = { ...payload, departureDate: now - 20, arrivalDate: now + 2400 };
  const approaching = snapshot({ departureDate: trip.departureDate, arrivalDate: trip.arrivalDate,
    statusLabel: "On Time", statusDetail: null, prevStopCode: "AJ", nextStopCode: "BR" });
  assert.equal(buildContentState(approaching, trip, "tracking").lastPassedIndex, -1);
  const leaving = { ...approaching, prevStopCode: "BR", nextStopCode: "BE" };
  assert.ok(buildContentState(leaving, trip, "tracking").lastPassedIndex >= 0);
});

test("Nov 13 QA (1605): stopped at an intermediate stop keeps Next on that stop despite the timetable", () => {
  const trip = { ...payload, departureDate: now - 30 * 60, arrivalDate: now + 10 * 60 };
  const times = [0, 5, 10, 15, 20, 30, 40].map((m) => trip.departureDate + m * 60);
  const next = buildContentState(snapshot({ departureDate: trip.departureDate, arrivalDate: trip.arrivalDate,
    corridorStopTimes: times, atStationCode: "WE", isInMotion: false, statusLabel: "Departed", statusDetail: null }),
    trip, "tracking", 3);
  assert.equal(next.lastPassedIndex, 2);
});

test("1239: moving at stale Union advances departure once the grace has passed", () => {
  const trip = { ...payload, fromCode: "UN", toCode: "AL", stopCodes: ["UN", "EX", "MI", "AL"],
    departureDate: now - 150, arrivalDate: now + 4200 };
  const next = buildContentState(snapshot({ departureDate: trip.departureDate, arrivalDate: trip.arrivalDate,
    corridorStopCodes: trip.stopCodes, atStationCode: "UN", prevStopCode: "UN", nextStopCode: null,
    statusDetail: "+1m", trainDistanceToOriginKm: 0 }), trip, "tracking");
  assert.equal(next.lastPassedIndex, 0);
  assert.equal(next.statusDetail, "+1m");
  assert.equal(next.departureDate, trip.departureDate);
  assert.equal(next.arrivalDate, trip.arrivalDate);
  assert.doesNotMatch(attentionUpdate(next, next, trip, {}, now).alert?.title ?? "", /Arrived at Union/);
});

test("9029: a late train still listed at its origin is dwelling, even when GO flags motion", () => {
  const trip = { ...payload, fromCode: "PIN", toCode: "UN", stopCodes: ["PIN", "RO", "GU", "UN"],
    departureDate: now - 130, arrivalDate: now + 2700 };
  const state = (overrides: Record<string, unknown>) => buildContentState(snapshot({ departureDate: trip.departureDate,
    arrivalDate: trip.arrivalDate, corridorStopCodes: trip.stopCodes, atStationCode: "PIN", prevStopCode: "PIN",
    nextStopCode: null, isInMotion: true, statusDetail: "+5m", trainDistanceToOriginKm: 0, ...overrides }), trip, "tracking");
  assert.equal(state({}).lastPassedIndex, -1);
  // A real leave clears At within a poll.
  assert.equal(state({ atStationCode: null }).lastPassedIndex, 0);
});

test("motion at origin several minutes early is positioning, not departure", () => {
  const trip = { ...payload, departureDate: now + 300 };
  const next = buildContentState(snapshot({ departureDate: trip.departureDate, atStationCode: "BR",
    prevStopCode: "BR", nextStopCode: "BE", trainDistanceToOriginKm: 0 }), trip, "tracking");
  assert.equal(next.lastPassedIndex, -1);
});

test("a delayed train confirmed stopped at origin stays boarding after scheduled departure", () => {
  const next = buildContentState(snapshot({ atStationCode: "BR", prevStopCode: "BR",
    nextStopCode: "BE", isInMotion: false, trainDistanceToOriginKm: 0 }), payload, "tracking");
  assert.equal(next.lastPassedIndex, -1);
});

test("once departed, a stale origin report cannot return the train to boarding", () => {
  const next = buildContentState(snapshot({ atStationCode: "BR", prevStopCode: "BR",
    isInMotion: false, trainDistanceToOriginKm: 0 }), payload, "tracking", 0);
  assert.ok(next.lastPassedIndex >= 0);
});

test("moving away after departure is not blocked by distance from the origin", () => {
  const next = buildContentState(snapshot({ prevStopCode: "BR", trainDistanceToOriginKm: 1.2 }), payload, "tracking");
  assert.ok(next.lastPassedIndex >= 0);
});

test("3625: the timetable floor follows real stop times, so Bloor is not passed at 4:43", () => {
  const codes = ["UN", "BL", "MD", "WE", "ET", "MA", "BE", "BR"];
  const departure = now - 9 * 60;
  const offsets = [0, 10, 15, 19, 24, 31, 37, 45].map((m) => departure + m * 60);
  const trip = { ...payload, fromCode: "UN", toCode: "BR", stopCodes: codes,
    departureDate: departure, arrivalDate: departure + 45 * 60 };
  const base = snapshot({ departureDate: trip.departureDate, arrivalDate: trip.arrivalDate,
    corridorStopCodes: codes, nextStopCode: "BL", statusLabel: "Departed", statusDetail: null });
  const even = buildContentState(base, trip, "tracking", 0);
  assert.equal(even.lastPassedIndex, 1, "even spacing alone runs ahead of the train");
  const timed = buildContentState({ ...base, corridorStopTimes: offsets }, trip, "tracking", 0);
  assert.equal(timed.lastPassedIndex, 0);
  assert.deepEqual(timed.stopTimes, offsets);
});

test("3760: a late train still short of the origin keeps its delayed departure and is not departed", async (t) => {
  const { refreshTripSnapshot } = await import("../lib/trip-updater.js");
  const trip = { ...payload, tripNumber: "3760", stopCodes: ["BR", "BE", "UN"],
    departureDate: now - 100, arrivalDate: now + 2000 };
  t.mock.method(globalThis, "fetch", async (input: string) => new Response(JSON.stringify(
    String(input).includes("ServiceataGlance")
      ? { ServiceataGlance: { Trains: [{ TripNumber: "3760", IsInMotion: false, DelaySeconds: 240,
          Latitude: 43.70, Longitude: -79.80 }] } }
      : { Trips: [] }
  ), { status: 200, headers: { "Content-Type": "application/json" } }));
  const previous = { ...buildContentState(snapshot({ departureDate: trip.departureDate,
    arrivalDate: trip.arrivalDate, corridorStopCodes: trip.stopCodes, isInMotion: true }), trip, "tracking"),
    lastPassedIndex: -1, statusLabel: "Delayed", statusDetail: "+3m" };
  const next = await refreshTripSnapshot(trip, previous);
  assert.equal(next.departureDate, trip.departureDate + 240);
  assert.equal(next.statusLabel, "Delayed");
  assert.equal(buildContentState(next, trip, "tracking").lastPassedIndex, -1);
});

test("3539: early staging never pulls boarding times forward, including after a bad push", async (t) => {
  const { refreshTripSnapshot } = await import("../lib/trip-updater.js");
  const trip = { ...payload, tripNumber: "3539", fromCode: "UN", toCode: "MO",
    stopCodes: ["UN", "BL", "MD", "WE", "ET", "MA", "BE", "BR", "MO"],
    departureDate: now + 550, arrivalDate: now + 3610 };
  let delay = -569;
  t.mock.method(globalThis, "fetch", async (input: string) => new Response(JSON.stringify(
    String(input).includes("ServiceataGlance")
      ? { ServiceataGlance: { Trains: [{ TripNumber: "3539", AtStationCode: "UN",
          PrevStopCode: "UN", NextStopCode: "JOHN", IsInMotion: false, DelaySeconds: delay }] } }
      : { Trips: [] }
  ), { status: 200, headers: { "Content-Type": "application/json" } }));
  for (delay of [-569, -330, 0, 89]) {
    const previous = { ...buildContentState(snapshot({ departureDate: trip.departureDate,
      arrivalDate: trip.arrivalDate, corridorStopCodes: trip.stopCodes, atStationCode: "UN",
      isInMotion: false }), trip, "tracking"),
      statusLabel: "Early", statusDetail: "−5m", departureDate: trip.departureDate - 330,
      arrivalDate: trip.arrivalDate - 330 };
    const next = await refreshTripSnapshot(trip, previous);
    assert.equal(next.departureDate, trip.departureDate + Math.max(0, delay >= 60 ? delay : 0));
    assert.equal(next.arrivalDate, trip.arrivalDate + Math.max(0, delay >= 60 ? delay : 0));
    assert.equal(next.statusLabel, "Boarding");
    assert.equal(next.statusDetail, null);
    assert.equal(buildContentState(next, trip, "tracking").lastPassedIndex, -1);
  }
});

test("2726: a moving train whose next stop is the origin stays pre-departure past the clock grace", async (t) => {
  const { refreshTripSnapshot } = await import("../lib/trip-updater.js");
  const trip = { ...payload, tripNumber: "2726", fromCode: "SR", toCode: "UN",
    stopCodes: ["SR", "ER", "CO", "DI", "KP", "UN"],
    departureDate: now - 240, arrivalDate: now + 2300 };
  let glanceRow: Record<string, unknown> = { TripNumber: "2726", PrevStopCode: "ME", NextStopCode: "SR",
    IsInMotion: true, DelaySeconds: 87 };
  t.mock.method(globalThis, "fetch", async (input: string) => new Response(JSON.stringify(
    String(input).includes("ServiceataGlance")
      ? { ServiceataGlance: { Trains: [glanceRow] } }
      : { Trips: [] }
  ), { status: 200, headers: { "Content-Type": "application/json" } }));
  const previous = { ...buildContentState(snapshot({ departureDate: trip.departureDate + 87,
    arrivalDate: trip.arrivalDate, corridorStopCodes: trip.stopCodes, isInMotion: true }), trip, "tracking"),
    lastPassedIndex: -1, statusLabel: "Delayed", statusDetail: "+1m" };

  const approaching = await refreshTripSnapshot(trip, previous);
  assert.notEqual(approaching.statusLabel.toLowerCase(), "departed");
  assert.equal(buildContentState(approaching, trip, "tracking").lastPassedIndex, -1);

  glanceRow = { TripNumber: "2726", AtStationCode: "H403", PrevStopCode: "H403", NextStopCode: "ER",
    IsInMotion: true, DelaySeconds: 67 };
  const left = await refreshTripSnapshot(trip, buildContentState(approaching, trip, "tracking"));
  assert.ok(buildContentState(left, trip, "tracking").lastPassedIndex >= 0);
});

test("2726: a frozen next-stop-is-origin glance stops holding 5 min past the expected departure", async (t) => {
  const { refreshTripSnapshot } = await import("../lib/trip-updater.js");
  const trip = { ...payload, tripNumber: "2726", fromCode: "SR", toCode: "UN",
    stopCodes: ["SR", "ER", "CO", "DI", "KP", "UN"],
    departureDate: now - 600, arrivalDate: now + 2000 };
  t.mock.method(globalThis, "fetch", async (input: string) => new Response(JSON.stringify(
    String(input).includes("ServiceataGlance")
      ? { ServiceataGlance: { Trains: [{ TripNumber: "2726", PrevStopCode: "ME", NextStopCode: "SR",
          IsInMotion: true, DelaySeconds: 87 }] } }
      : { Trips: [] }
  ), { status: 200, headers: { "Content-Type": "application/json" } }));
  const previous = { ...buildContentState(snapshot({ departureDate: trip.departureDate + 87,
    arrivalDate: trip.arrivalDate, corridorStopCodes: trip.stopCodes, isInMotion: true }), trip, "tracking"),
    lastPassedIndex: -1, statusLabel: "Delayed", statusDetail: "+1m" };
  const next = await refreshTripSnapshot(trip, previous);
  assert.ok(buildContentState(next, trip, "tracking").lastPassedIndex >= 0);
});
