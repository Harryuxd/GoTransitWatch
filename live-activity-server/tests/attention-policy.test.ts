import assert from "node:assert/strict";
import { test } from "node:test";
import { attentionUpdate, intermediateStopNotificationCodes, shouldAlertDelay } from "../lib/attention-policy.js";
import { mergeStopNotificationHistory } from "../lib/session-store.js";
import type { ContentState, TripReminderPayload } from "../lib/types.js";
import fixture from "../fixtures/register-smoke.json";

const payload: TripReminderPayload = {
  ...fixture.payload, fromCode: "UN", toCode: "NI", fromName: "Union Station", toName: "Niagara Falls",
  lineName: "Lakeshore West", tripNumber: "1977", departureDate: 10000, arrivalDate: 17200,
};
const now = 13600;
const state = (changes: Partial<ContentState> = {}): ContentState => ({
  ...fixture.contentState, departureDate: payload.departureDate, arrivalDate: payload.arrivalDate,
  statusLabel: "Departed", statusDetail: null, isInMotion: true, atStationCode: "AL",
  prevStopCode: "AL", nextStopCode: null, lastPassedIndex: 5,
  stopCodes: ["UN", "CL", "OA", "BO", "AP", "BU", "AL", "WR", "CF", "SCTH", "NI"], ...changes,
});

test("1977: moving with empty Next approaches West Harbour, never arrives at stale Aldershot", () => {
  const next = state();
  const result = attentionUpdate(next, next, payload, {}, now);
  assert.equal(result.alert?.title, "Approaching West Harbour");
  assert.deepEqual(result.history.approachingStops, ["WR"]);
  assert.equal(result.history.arrivedStops, undefined);
  assert.equal(attentionUpdate(next, next, payload, result.history, now).alert, undefined);
});

test("boarding and arrival alerts are quiet so they don't expand the Island; stop alerts aren't", () => {
  const boarding = state({ statusLabel: "Boarding", lastPassedIndex: -1, isInMotion: false, atStationCode: "UN", prevStopCode: null });
  const inbound = state({ statusLabel: "On Time", lastPassedIndex: -1, isInMotion: true, atStationCode: "EX", prevStopCode: null });
  const boarded = attentionUpdate(inbound, boarding, payload, {}, now).alert;
  assert.equal(boarded?.title, "Train Arrived at Union Station");
  assert.equal(boarded?.quiet, true);
  // Already at the platform when tracking started: boarding, not "arrived" (Nov 13).
  assert.equal(attentionUpdate(boarding, boarding, payload, {}, now).alert?.title, "Train Boarding at Union Station");
  // The app already posted it before registering.
  assert.equal(attentionUpdate(boarding, boarding, payload, { boarded: true }, now).alert?.title?.startsWith("Train"), undefined);

  const arrived = state({ statusLabel: "Arrived", lastPassedIndex: 10 });
  const welcome = attentionUpdate(arrived, arrived, payload, {}, now).alert;
  assert.equal(welcome?.title, "Welcome to Niagara Falls!");
  assert.equal(welcome?.quiet, true);

  const moving = state();
  assert.equal(attentionUpdate(moving, moving, payload, {}, now).alert?.quiet, undefined);
});

test("an unconfirmed train warning is quiet", () => {
  const next = state();
  const alert = attentionUpdate(next, next, payload, {}, now, undefined, true).alert;
  assert.equal(alert?.title, "Can't confirm your train");
  assert.equal(alert?.quiet, true);
});

test("1977: Prev=CF advances past stale At=AL", () => {
  assert.deepEqual(intermediateStopNotificationCodes(state({ prevStopCode: "CF" }), payload, now), {
    approaching: "SCTH", reached: null,
  });
});

test("stopped at a passenger stop is resolved but never alerts", () => {
  const next = state({ isInMotion: false, prevStopCode: "BU" });
  assert.equal(intermediateStopNotificationCodes(next, payload, now).reached, "AL");
  const result = attentionUpdate(next, next, payload, {}, now);
  assert.equal(result.alert, undefined);
  assert.equal(result.history.arrivedStops, undefined);
});

test("stale stopped At behind Prev and unknown motion never confirm an arrival", () => {
  for (const next of [state({ isInMotion: false, prevStopCode: "CF" }), state({ isInMotion: null, prevStopCode: null })]) {
    assert.deepEqual(intermediateStopNotificationCodes(next, payload, now), { approaching: null, reached: null });
  }
});

test("internal track codes cannot become rider stops", () => {
  const next = state({ atStationCode: "SCOT", prevStopCode: "KING", nextStopCode: "BATHE", isInMotion: false });
  assert.deepEqual(intermediateStopNotificationCodes(next, payload, now), { approaching: null, reached: null });
});

test("destination, past arrival and outside rider corridor are excluded", () => {
  assert.deepEqual(intermediateStopNotificationCodes(state({ prevStopCode: "SCTH", lastPassedIndex: 9 }), payload, now), { approaching: null, reached: null });
  assert.deepEqual(intermediateStopNotificationCodes(state(), payload, payload.arrivalDate + 1), { approaching: null, reached: null });
  assert.deepEqual(intermediateStopNotificationCodes(state({ isInMotion: false, atStationCode: "CL" }), { ...payload, fromCode: "AL" }, now), { approaching: null, reached: null });
});

test("milestone preferences suppress intermediate alerts", () => {
  const next = state();
  assert.equal(attentionUpdate(next, next, payload, {}, now, { platforms: true, delays: true, milestones: false }).alert, undefined);
});

test("a delay winning the push does not consume the stop alert", () => {
  const next = state({ statusDetail: "+5m" });
  const delay = attentionUpdate(next, next, payload, {}, now);
  assert.equal(delay.alert?.title, "Delayed 5m");
  assert.equal(delay.history.approachingStops, undefined);
  const stop = attentionUpdate(next, next, payload, delay.history, now + 15);
  assert.equal(stop.alert?.title, "Approaching West Harbour");
});

test("registration merges local stop history without losing server history", () => {
  const history = mergeStopNotificationHistory({ delay: 5, approachingStops: ["AL"], arrivedStops: ["BU"] }, {
    approachingStops: ["AL", "WR"], arrivedStops: ["AL"],
  });
  assert.deepEqual(history, { delay: 5, approachingStops: ["AL", "WR"], arrivedStops: ["BU", "AL"] });
  const next = state();
  assert.equal(attentionUpdate(next, next, payload, history, now).alert, undefined);
});


test("an elapsed timetable does not invent intervening stop alerts", () => {
  const next = state({ atStationCode: null, prevStopCode: null, lastPassedIndex: 0 });
  assert.deepEqual(intermediateStopNotificationCodes(next, payload, payload.arrivalDate - 600), {
    approaching: "CL", reached: null,
  });
});

test("a missing Next and Prev can still use passenger spine progress", () => {
  const next = state({ atStationCode: null, prevStopCode: null, lastPassedIndex: 6 });
  assert.deepEqual(intermediateStopNotificationCodes(next, payload, now), { approaching: "WR", reached: null });
});

test("a stop alert held behind a delay is discarded when the train has moved on", () => {
  const next = state({ statusDetail: "+5m" });
  const delay = attentionUpdate(next, next, payload, {}, now);
  const advanced = state({ statusDetail: "+5m", prevStopCode: "CF" });
  assert.equal(attentionUpdate(next, advanced, payload, delay.history, now + 15).alert?.title, "Approaching St. Catharines");
});

test("closed-app journey continues stop by stop after Aldershot", () => {
  const events: Array<[Partial<ContentState>, string | undefined]> = [
    [{}, "Approaching West Harbour"],
    [{ isInMotion: false, atStationCode: "WR", prevStopCode: "AL", lastPassedIndex: 6 }, undefined],
    [{ atStationCode: "WR", prevStopCode: "WR", lastPassedIndex: 7 }, "Approaching Confederation"],
    [{ isInMotion: false, atStationCode: "CF", prevStopCode: "WR", lastPassedIndex: 7 }, undefined],
    [{ atStationCode: "CF", prevStopCode: "CF", lastPassedIndex: 8 }, "Approaching St. Catharines"],
  ];
  let history = {};
  let previous = state();
  for (const [changes, title] of events) {
    const next = state(changes);
    const result = attentionUpdate(previous, next, payload, history, now);
    assert.equal(result.alert?.title, title);
    history = result.history;
    assert.equal(attentionUpdate(next, next, payload, history, now).alert, undefined);
    previous = next;
  }
});


test("schedule-only bus progress never invents train boarding or GPS milestones", () => {
  const busPayload = { ...payload, mode: "bus", lineCode: "17", stopCodes: ["00201", "02519"] };
  const scheduled = state({ statusLabel: "Live tracking unavailable", statusDetail: "Scheduled times",
    isInMotion: null, atStationCode: null, prevStopCode: null, lastPassedIndex: 0 });
  assert.equal(attentionUpdate(scheduled, scheduled, busPayload, {}, now, undefined, true).alert, undefined);
});

test("bus push refresh preserves the whole saved journey without consulting the train feeds", async () => {
  const { refreshTripSnapshot } = await import("../lib/trip-updater.js");
  const busPayload = { ...payload, mode: "bus", lineCode: "17", stopCodes: ["00201", "02519"] };
  const snapshot = await refreshTripSnapshot(busPayload);
  assert.equal(snapshot.departureDate, busPayload.departureDate);
  assert.equal(snapshot.arrivalDate, busPayload.arrivalDate);
  assert.equal(snapshot.statusDetail, "Scheduled times");
  assert.equal(snapshot.isInMotion, null);
  assert.equal(snapshot.atStationCode, null);
  assert.deepEqual(snapshot.corridorStopCodes, busPayload.stopCodes);
});

test("a confirmed cancellation alerts once, loudly, and stays quiet if the status flaps", () => {
  const cancelled = state({ statusLabel: "Cancelled", lastPassedIndex: -1, isInMotion: null, atStationCode: null, prevStopCode: null });
  const first = attentionUpdate(cancelled, cancelled, payload, {}, 9000);
  assert.equal(first.alert?.title, "Trip cancelled");
  assert.match(first.alert!.body, /^GO has cancelled the \d{1,2}:\d{2} [AP]M Lakeshore West train from Union Station to Niagara Falls\. Check the next departure\.$/);
  assert.equal(first.alert?.quiet, true, "a banner like platform and delay changes; only stop approaches expand the Island");
  assert.equal(first.history.cancelled, true);
  assert.equal(attentionUpdate(cancelled, cancelled, payload, first.history, 9060).alert, undefined);
  const reinstated = state({ statusLabel: "On Time", lastPassedIndex: -1, isInMotion: null, atStationCode: null, prevStopCode: null });
  const back = attentionUpdate(cancelled, reinstated, payload, first.history, 9120);
  assert.equal(back.history.cancelled, true);
  assert.equal(attentionUpdate(reinstated, cancelled, payload, back.history, 9180).alert, undefined);

  // Nothing else fires on a cancelled card, even with the train sitting at the origin.
  const atOrigin = state({ statusLabel: "Cancelled", lastPassedIndex: -1, isInMotion: false, atStationCode: "UN", prevStopCode: null });
  assert.equal(attentionUpdate(atOrigin, atOrigin, payload, first.history, 9200).alert, undefined);
  assert.equal(attentionUpdate(atOrigin, atOrigin, { ...payload, mode: "bus" }, {}, 9200).alert?.body.includes(" bus from "), true);
});

test("cancellation and the hedged Can't-confirm warning never both fire for one trip", () => {
  const pre = { lastPassedIndex: -1, isInMotion: null, atStationCode: null, prevStopCode: null } as const;
  const cancelled = state({ statusLabel: "Cancelled", ...pre });
  const ghost = state({ statusLabel: "Live tracking unavailable", ...pre });

  const told = attentionUpdate(cancelled, cancelled, payload, {}, 9000);
  assert.equal(attentionUpdate(cancelled, ghost, payload, told.history, 9060, undefined, true).alert, undefined);

  const warned = attentionUpdate(ghost, ghost, payload, {}, 9000, undefined, true);
  assert.equal(warned.alert?.title, "Can't confirm your train");
  assert.equal(warned.history.unverifiedNotified, true);
  const reappeared = attentionUpdate(ghost, cancelled, payload, warned.history, 9060);
  assert.equal(reappeared.alert, undefined);
  assert.equal(reappeared.history.cancelled, true);
  // Sessions warned before the sticky flag existed still carry unverified: true.
  assert.equal(attentionUpdate(ghost, cancelled, payload, { unverified: true }, 9060).alert, undefined);
});

test("the cancellation alert follows the Delay updates preference", () => {
  const cancelled = state({ statusLabel: "Cancelled", lastPassedIndex: -1, isInMotion: null, atStationCode: null, prevStopCode: null });
  const off = attentionUpdate(cancelled, cancelled, payload, {}, 9000, { platforms: true, delays: false, milestones: true });
  assert.equal(off.alert, undefined);
  assert.equal(off.history.cancelled, true, "turning the toggle back on later doesn't replay it");
  const milestonesOff = attentionUpdate(cancelled, cancelled, payload, {}, 9000, { platforms: false, delays: true, milestones: false });
  assert.equal(milestonesOff.alert?.title, "Trip cancelled");
  // A Can't-confirm warning muted by the milestones toggle never reached the rider, so cancellation still does.
  const ghost = state({ statusLabel: "Live tracking unavailable", lastPassedIndex: -1, isInMotion: null, atStationCode: null, prevStopCode: null });
  const muted = attentionUpdate(ghost, ghost, payload, {}, 9000, { platforms: true, delays: true, milestones: false }, true);
  assert.equal(muted.alert, undefined);
  const after = attentionUpdate(ghost, cancelled, payload, { ...muted.history, unverified: false }, 9060);
  assert.equal(after.alert?.title, "Trip cancelled");
});

test("the same platforms spelled differently are not a platform change (trip 9626)", () => {
  const previous = state({ fromPlatformText: "Platform 7 & 8", statusLabel: "On Time", isInMotion: false, lastPassedIndex: -1, atStationCode: null, prevStopCode: null });
  const next = state({ fromPlatformText: "Platform 7/8", statusLabel: "On Time", isInMotion: false, lastPassedIndex: -1, atStationCode: null, prevStopCode: null });
  assert.doesNotMatch(attentionUpdate(previous, next, payload, { platform: "Platform 7 & 8" }, now).alert?.title ?? "", /Platform/);
  const moved = state({ fromPlatformText: "Platform 9 & 10", statusLabel: "On Time", isInMotion: false, lastPassedIndex: -1, atStationCode: null, prevStopCode: null });
  assert.equal(attentionUpdate(previous, moved, payload, { platform: "Platform 7 & 8" }, now).alert?.title, "Platform Changed: Platform 9 & 10");
});

test("only boarding, delay and approaching-destination alerts chime", () => {
  const boarding = state({ statusLabel: "Boarding", lastPassedIndex: -1, isInMotion: false, atStationCode: "UN", prevStopCode: null });
  assert.equal(attentionUpdate(boarding, boarding, payload, {}, now).alert?.sound, "announcement-chime.caf");
  const late = state({ statusLabel: "Delayed", statusDetail: "+6m", arrivalDate: payload.arrivalDate + 360 });
  assert.equal(attentionUpdate(late, late, payload, { approachingStops: ["WR"] }, now).alert?.sound, "announcement-chime.caf");
  const nearEnd = state({ lastPassedIndex: 9, arrivalDate: now + 240 });
  assert.equal(attentionUpdate(nearEnd, nearEnd, payload, {}, now).alert?.title, "Approaching Niagara Falls");
  assert.equal(attentionUpdate(nearEnd, nearEnd, payload, {}, now).alert?.sound, "announcement-chime.caf");
  const moving = state();
  assert.equal(attentionUpdate(moving, moving, payload, {}, now).alert?.sound, "default");
  const arrived = state({ statusLabel: "Arrived", lastPassedIndex: 10 });
  assert.equal(attentionUpdate(arrived, arrived, payload, {}, now).alert?.sound, "default");
});

test("9029/9026: delay alerts step 5m before departure, only 10m worse on board", () => {
  // 9029 went 5 → 37 → 22m in 3-minute steps; the old rule sent 17 delay alerts.
  let last: number | undefined; let sent = 0;
  for (const d of [5, 8, 12, 15, 18, 21, 24, 28, 31, 34, 37]) if (shouldAlertDelay(d, last, false)) { last = d; sent++; }
  for (const d of [34, 31, 28, 25, 22, 25]) if (shouldAlertDelay(d, last, true)) { last = d; sent++; }
  assert.equal(sent, 6);
  assert.equal(shouldAlertDelay(20, 8, true), true);
  assert.equal(shouldAlertDelay(5, 20, false), true);
});
