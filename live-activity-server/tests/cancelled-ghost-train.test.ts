import assert from "node:assert/strict";
import { test, type TestContext } from "node:test";
import { liveTrainUsable, tripScheduleCancelled, type ActiveTrainRecord } from "../lib/go-transit.js";
import { encodeSwiftDate } from "../lib/swift-date.js";
import { refreshTripSnapshot, type GOFeedSources } from "../lib/trip-updater.js";
import type { TripReminderPayload } from "../lib/types.js";

// Trip 3230 (Bramalea 18:58 → Union, 2026-11-27): GO cancelled it, the board dropped it,
// Schedule/Trip answered Status "C" with no stops, and the glance kept a frozen row at Bloor.
const clock = (hhmm: string) => new Date(`2026-11-27T${hhmm}:00-05:00`);
const toronto = (hhmm: string) => encodeSwiftDate(clock(hhmm));
const at = (t: TestContext, hhmm: string) => t.mock.timers.enable({ apis: ["Date"], now: clock(hhmm) });

const ghost: ActiveTrainRecord = {
  TripNumber: "3230", LineCode: "GT", FirstStopCode: "BE", LastStopCode: "UN", AtStationCode: "BL",
  PrevStopCode: "BL", NextStopCode: "PAWE", IsInMotion: true, DelaySeconds: -3508,
  Latitude: 43.657691, Longitude: -79.450937, ModifiedDate: "2026-11-27 18:25:33",
};
const cancelledSchedule = { Metadata: { ErrorCode: "200" }, Trips: [{ Number: "3230", Status: "C", Stops: [] }] };

function payload(): TripReminderPayload {
  return {
    id: "3230", routeLabel: "Bramalea GO → Union Station GO", fromCode: "BE", toCode: "UN",
    fromName: "Bramalea GO", toName: "Union Station GO", departureDate: toronto("18:58"), arrivalDate: toronto("19:35"),
    lineName: "Kitchener", lineCode: "KI", tripNumber: "3230", platformText: "4 · Scheduled",
    statusLabel: "On Time", statusDetail: null, stopCodes: ["BE", "MA", "WE", "MD", "BL", "UN"],
  } as TripReminderPayload;
}

function feeds(schedule: unknown, trains: ActiveTrainRecord[]): GOFeedSources {
  return {
    nextService: async () => ({ NextService: { Lines: [] } }),
    tripSchedule: async () => schedule,
    activeTrains: async () => ({ Trips: { Trip: trains } }),
    unionDepartures: async () => null,
  };
}

test("3230: a trip GO's timetable marks C shows Cancelled, not the ghost at Bloor", async (t) => {
  at(t, "18:35");
  const snap = await refreshTripSnapshot(payload(), null, feeds(cancelledSchedule, [ghost]));
  assert.equal(snap.statusLabel, "Cancelled");
  assert.notEqual(snap.atStationCode, "BL");
  assert.notEqual(snap.prevStopCode, "BL");
});

test("3230: the frozen glance row alone doesn't put the train past stops", async (t) => {
  at(t, "18:35");
  const snap = await refreshTripSnapshot(payload(), null, feeds(null, [ghost]));
  assert.notEqual(snap.atStationCode, "BL");
  assert.ok((snap.lastPassedIndex ?? -1) < 0, "no stop passed before departure");
});

test("Schedule/Trip status C is read only from the trip's own Status", () => {
  assert.equal(tripScheduleCancelled(cancelledSchedule), true);
  assert.equal(tripScheduleCancelled({ Trips: [{ Number: "3232", Status: null, Stops: [{ Code: "BE" }] }] }), false);
  assert.equal(tripScheduleCancelled({ Trips: { Trip: [{ Number: "3230", Status: "C" }] } }), true);
  assert.equal(tripScheduleCancelled(null), false);
});

test("live positions: ghosts are dropped, staged and running trains are kept", () => {
  const now = toronto("18:35");
  assert.equal(liveTrainUsable(ghost, now), false);
  assert.equal(liveTrainUsable({ ...ghost, ModifiedDate: "2026-11-27 18:35:20" }, now), false, "far early away from origin");
  assert.equal(liveTrainUsable({ ...ghost, DelaySeconds: 0, ModifiedDate: "2026-11-27 18:20:00" }, now), false, "moving, silent 15 min");
  assert.equal(liveTrainUsable({ ...ghost, AtStationCode: "BE", PrevStopCode: "BE", IsInMotion: false,
    DelaySeconds: -1800, ModifiedDate: "2026-11-27 18:10:00" }, now), true, "staged early at the origin");
  assert.equal(liveTrainUsable({ ...ghost, DelaySeconds: 120, ModifiedDate: "2026-11-27 18:34:50" }, now), true);
});
