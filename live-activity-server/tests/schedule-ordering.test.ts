import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { corridorStopCodesFromStops, shouldEndSession } from "../lib/trip-updater.js";
import { findTripStopDictionaries, dateFromTransitTime, tripDestinationArrivalTimes } from "../lib/go-transit.js";
import type { RegisterSessionBody, TripSnapshot } from "../lib/types.js";

test("3539 overnight server pushes retain all seven stops after Union in travel order", () => {
  const raw = JSON.parse(readFileSync(new URL("../../Go Transit-TrackerTests/TestFixtures/trip_3539_unordered_midnight.json", import.meta.url), "utf8"));
  const departure = dateFromTransitTime("2026-10-16 23:34:00", 0)!;
  assert.deepEqual(corridorStopCodesFromStops(findTripStopDictionaries(raw), "UN", "BR", departure),
    ["UN", "BL", "MD", "WE", "ET", "MA", "BE", "BR"]);
});

test("3539 midnight arrival cannot end a newly-added Live Activity as already finished", () => {
  const raw = JSON.parse(readFileSync(new URL("../../Go Transit-TrackerTests/TestFixtures/trip_3539_unordered_midnight.json", import.meta.url), "utf8"));
  const fixture: RegisterSessionBody = JSON.parse(readFileSync(new URL("../fixtures/register-smoke.json", import.meta.url), "utf8"));
  const departure = dateFromTransitTime("2026-10-16 23:34:00", 0)!;
  const destination = findTripStopDictionaries(raw).find(stop => stop.Code === "BR")!;
  const times = tripDestinationArrivalTimes(destination, departure);
  assert.equal(times.scheduled, dateFromTransitTime("2026-10-17 00:19:00", 0));
  assert.equal(times.computed, times.scheduled);
  const payload = { ...fixture.payload, departureDate: departure, arrivalDate: times.scheduled! };
  const snapshot: TripSnapshot = { ...fixture.contentState, departureDate: departure, arrivalDate: times.scheduled!,
    prevStopCode: null, nextStopCode: "BL" };
  assert.equal(shouldEndSession(payload, snapshot, "tracking", departure - 1800), false);
  assert.equal(shouldEndSession(payload, snapshot, "tracking", departure + 1200), false);
  assert.equal(shouldEndSession(payload, snapshot, "tracking", times.scheduled! + 121), true);
});
