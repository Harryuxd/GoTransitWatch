import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import {
  dateFromTransitTime,
  fetchTripScheduleForServiceDay,
  findTripStopDictionaries,
  snapToTripDay,
  tripDestinationArrivalTimes,
  tripOriginDepartureTimes,
} from "../lib/go-transit.js";

// Lakeshore West 1041: Union 12:17 AM → Oakville 1:06 AM on Mon Oct 19. Metrolinx files it under
// Sunday's service day as "24:17" / "25:06"; Schedule/Trip for 20261019 returns 204 No Content.
const trip1041 = JSON.parse(readFileSync(
  new URL("../../Go Transit-TrackerTests/TestFixtures/trip_1041_after_midnight.json", import.meta.url), "utf8"));
const noContent = { Metadata: { ErrorCode: "204", ErrorMessage: "No Content" }, Trips: [] };
const departure = dateFromTransitTime("2026-10-19 00:17:00", 0)!;
const arrival = dateFromTransitTime("2026-10-19 01:06:00", 0)!;

test("1041 after-midnight schedule is found on the previous service day", async () => {
  const asked: string[] = [];
  const data = await fetchTripScheduleForServiceDay(departure, "1041", async (day) => {
    asked.push(day);
    return day === "20261018" ? trip1041 : noContent;
  });
  assert.deepEqual(asked, ["20261019", "20261018"]);
  assert.equal(findTripStopDictionaries(data).length, 7);
});

test("1041 is only reported absent when both service days are cleanly empty", async () => {
  const empty = await fetchTripScheduleForServiceDay(departure, "1041", async () => noContent);
  assert.equal(findTripStopDictionaries(empty).length, 0);
  assert.notEqual(empty, null);

  const failed = await fetchTripScheduleForServiceDay(departure, "1041", async (day) => {
    if (day === "20261018") throw new Error("timeout");
    return noContent;
  });
  assert.equal(failed, null);
});

test("daytime trips never fall back to the previous day", async () => {
  const asked: string[] = [];
  await fetchTripScheduleForServiceDay(dateFromTransitTime("2026-10-19 08:17:00", 0)!, "1041", async (day) => {
    asked.push(day);
    return noContent;
  });
  assert.deepEqual(asked, ["20261019"]);
});

test("1041 24:17 / 25:06 clocks land on the trip's own night, not tomorrow", () => {
  const stops = findTripStopDictionaries(trip1041);
  const union = stops.find((stop) => stop.Code === "UN")!;
  const oakville = stops.find((stop) => stop.Code === "OA")!;
  assert.equal(snapToTripDay(tripOriginDepartureTimes(union, departure).scheduled, departure), departure);
  assert.equal(snapToTripDay(tripDestinationArrivalTimes(oakville, departure).scheduled, departure, true), arrival);
});

test("a service-day date stamped on an after-midnight time is moved forward", () => {
  const stamped = dateFromTransitTime("2026-10-18 00:17:00", departure);
  assert.equal(snapToTripDay(stamped, departure), departure);
  assert.equal(snapToTripDay(null, departure), null);
});
