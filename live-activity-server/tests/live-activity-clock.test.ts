import test from "node:test";
import assert from "node:assert/strict";
import { liveActivityStaleDate, liveActivityStartStaleDate } from "../lib/live-activity-clock.js";
const now = 1_790_000_000;
const epoch = 978_307_200;
const state = { departureDate: now + 60 - epoch, arrivalDate: now + 3600 - epoch };
test("a cached boarding snapshot expires at departure without another push", () => {
  assert.equal(liveActivityStaleDate(state, now), now + 60);
});
test("en-route position does not stay fresh until arrival", () => {
  assert.equal(liveActivityStaleDate({ ...state, departureDate: now - epoch - 60 }, now), now + 120);
});
test("a failed live lookup cannot renew a cached position", () => {
  assert.equal(liveActivityStaleDate(state, now, false), now - 1);
});
test("arrival also expires the last en-route snapshot", () => {
  assert.equal(liveActivityStaleDate({ departureDate: now - epoch - 300, arrivalDate: now + 20 - epoch }, now), now + 20);
});
test("a quiet pre-boarding push stays fresh for its longer keep-alive window", () => {
  const farState = { departureDate: now + 1500 - epoch, arrivalDate: now + 5000 - epoch };
  assert.equal(liveActivityStaleDate(farState, now, true, 360), now + 360);
});
test("a push-to-start card always gets a stale date before departure", () => {
  const far = { departureDate: now + 3 * 3600 - epoch, arrivalDate: now + 5 * 3600 - epoch };
  assert.equal(liveActivityStartStaleDate(far, now), now + 3 * 3600 - 25 * 60);
  assert.equal(liveActivityStartStaleDate(state, now), now + 60);
});

test("relevance score matches the app: boarding, then arrival, with a floor", async () => {
  const { liveActivityRelevanceScore: score } = await import("../lib/live-activity-clock.js");
  const now = 1_800_000_000;
  const at = (dep: number, arr: number) => score(
    { departureDate: now - 978_307_200 + dep, arrivalDate: now - 978_307_200 + arr }, now);
  assert.equal(at(1800, 3600), 0.75);   // boards in 30 min
  assert.equal(at(-600, 1800), 0.75);   // on board: arrives in 30 min
  assert.equal(at(0, 3600), 0.5);       // departure second counts as departed
  assert.equal(at(6 * 3600, 7 * 3600), 0.05);
  assert.equal(at(-3600, -60), 1);
  assert.equal(at(NaN, NaN), 0.05);
});
