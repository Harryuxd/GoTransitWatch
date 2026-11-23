import { test } from "node:test";
import assert from "node:assert/strict";
import {
  preferredPlatformText,
  samePlatforms,
  trackPlatformIsActual,
  tripPlatformIsActual,
  unionBoardPlatforms,
} from "../lib/go-transit.js";

// Trip 3625: Union posted 5 & 6; Schedule/Trip and NextService only ever say 5.
test("a shared Union platform survives refreshes that name only one of its tracks", () => {
  const shared = preferredPlatformText("Platform 5 · Scheduled", "5 & 6");
  assert.equal(shared, "Platform 5 & 6");
  assert.equal(preferredPlatformText(shared, "Platform 5 · Scheduled"), "Platform 5 & 6");
  assert.equal(preferredPlatformText(shared, "6"), "Platform 5 & 6");
  assert.equal(preferredPlatformText(shared, "9"), "Platform 9");
});

test("Union board platforms are keyed by trip number and skip unposted rows", () => {
  const platforms = unionBoardPlatforms({ AllDepartures: { Trip: [
    { TripNumber: "3625", Platform: "5 & 6" },
    { TripNumber: "1029", Platform: "-" },
    { TripNumber: "0912", Platform: "3" },
  ] } });
  assert.equal(platforms.get("3625"), "5 & 6");
  assert.equal(platforms.has("1029"), false);
  assert.equal(platforms.get("912"), "3");
});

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

test("3205: a \"· was\" schedule label is the same platform, and never narrows Union's shared one", () => {
  assert.equal(preferredPlatformText("Platform 9 & 10", "Platform 9 · was 04"), "Platform 9 & 10");
  assert.equal(preferredPlatformText("Platform 9 · was 04", "Platform 9"), "Platform 9 · was 04");
  assert.equal(preferredPlatformText("Platform 9 · was 04", "9 & 10"), "Platform 9 & 10");
  assert.equal(preferredPlatformText("Platform 9 · was 04", "Platform 11"), "Platform 11");
  assert.ok(samePlatforms("Platform 9 · was 04", "Platform 9"));
});

test("a guessed or timetable platform is the same platform, and a surer reading drops its marker", () => {
  assert.ok(samePlatforms("Platform 9 · Likely", "Platform 9"));
  assert.equal(preferredPlatformText("Platform 9 · Likely", "Platform 9"), "Platform 9");
  assert.equal(preferredPlatformText("9 · Likely", "9 · Scheduled"), "Platform 9 · Scheduled");
  assert.equal(preferredPlatformText("Platform 9", "9 · Likely"), "Platform 9");
  assert.equal(preferredPlatformText("Platform 9 & 10 · Likely", "9 & 10"), "Platform 9 & 10");
  assert.equal(preferredPlatformText("Platform 9 & 10", "9"), "Platform 9 & 10");
  assert.equal(preferredPlatformText("Platform 9 · Likely", "11"), "Platform 11");
});
