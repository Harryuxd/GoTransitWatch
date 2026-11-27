import assert from "node:assert/strict";
import { test } from "node:test";
import { boardByDepartureSeconds, buildContentState, liveDepartureOf } from "../lib/trip-updater.js";
import { nowSwiftDate } from "../lib/swift-date.js";
import type { TripReminderPayload, TripSnapshot } from "../lib/types.js";

process.env.METROLINX_API_KEY ??= "test-key";

// Trip 3860 (Nov 24): GO predicted +3m, the train left +1.5m, and the rider missed it.
const now = nowSwiftDate();
const scheduled = now + 4 * 60;
const payload: TripReminderPayload = {
  id: "3860", routeLabel: "Brampton Innovation District → Union", fromCode: "BR", toCode: "UN",
  fromName: "Brampton Innovation District", toName: "Union Station", departureDate: scheduled,
  arrivalDate: scheduled + 35 * 60, lineName: "Kitchener", lineCode: "KI", tripNumber: "3860",
  platformText: "2", statusLabel: "On Time", statusDetail: null, mode: "train",
  stopCodes: ["BR", "BE", "MA", "WE", "BL", "UN"],
};

function snapshot(delayMinutes: number, overrides: Partial<TripSnapshot> = {}): TripSnapshot {
  return {
    departureDate: scheduled + delayMinutes * 60, arrivalDate: payload.arrivalDate + delayMinutes * 60,
    statusLabel: "Delayed", statusDetail: `+${delayMinutes}m`, fromPlatformText: "2", toPlatformText: null,
    stopPlatforms: {}, isInMotion: true, atStationCode: null, atStationName: null,
    prevStopCode: "MO", nextStopCode: "BR", corridorStopCodes: payload.stopCodes,
    scheduledDepartureDate: scheduled, ...overrides,
  };
}

test("small delays count down to the timetable; large ones keep a 2-minute buffer", () => {
  assert.equal(boardByDepartureSeconds(scheduled, scheduled + 180), scheduled);
  assert.equal(boardByDepartureSeconds(scheduled, scheduled + 299), scheduled);
  assert.equal(boardByDepartureSeconds(scheduled, scheduled + 300), scheduled + 180);
  assert.equal(boardByDepartureSeconds(scheduled, scheduled + 480), scheduled + 360);
});

test("trip 3860: a +3m prediction counts to the timetable and keeps the delay text", () => {
  const state = buildContentState(snapshot(3), payload, "tracking", -1, true);
  assert.equal(state.departureDate, scheduled);
  assert.equal(state.liveDepartureDate, scheduled + 180);
  assert.equal(state.scheduledDepartureDate, scheduled);
  assert.equal(state.statusDetail, "+3m");
  assert.equal(liveDepartureOf(state), scheduled + 180, "the next poll seeds from the prediction");
});

test("older app builds keep the predicted departure", () => {
  const state = buildContentState(snapshot(3), payload, "tracking", -1, false);
  assert.equal(state.departureDate, scheduled + 180);
  assert.equal(state.liveDepartureDate, undefined);
});

test("once departed, the card shows the real departure time", () => {
  const state = buildContentState(snapshot(2, { statusLabel: "Departed", statusDetail: null,
    prevStopCode: "BR", nextStopCode: "BE" }), payload, "tracking", 0, true);
  assert.equal(state.departureDate, scheduled + 120);
  assert.equal(state.liveDepartureDate, undefined);
});
