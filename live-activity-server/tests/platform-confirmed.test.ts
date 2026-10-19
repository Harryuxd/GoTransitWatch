import { test } from "node:test";
import assert from "node:assert/strict";
import { trackPlatformIsActual, tripPlatformIsActual } from "../lib/go-transit.js";

// Yellow chip only when GO has assigned the platform; a scheduled track stays white.
test("Schedule/Trip track is confirmed only with Track.Actual", () => {
  assert.equal(trackPlatformIsActual({ Track: { Scheduled: "4", Actual: null } }), false);
  assert.equal(trackPlatformIsActual({ Track: { Scheduled: "4", Actual: "" } }), false);
  assert.equal(trackPlatformIsActual({ Track: { Scheduled: "4", Actual: "4" } }), true);
  assert.equal(trackPlatformIsActual({}), false);
});

test("NextService trip is confirmed only with ActualPlatform", () => {
  assert.equal(tripPlatformIsActual({ ScheduledPlatform: "4" }), false);
  assert.equal(tripPlatformIsActual({ ScheduledPlatform: "4", ActualPlatform: "4" }), true);
});
