import assert from "node:assert/strict";
import { test, type TestContext } from "node:test";
import { encodeSwiftDate } from "../lib/swift-date.js";
import {
  refreshTripSnapshot, terminalArrivalReached, terminalRecoveredDelaySeconds, type GOFeedSources,
} from "../lib/trip-updater.js";
import type { ContentState, TripReminderPayload } from "../lib/types.js";

// Trip 6935, Nov 25: 4 min 52 s late at Barrie South, timetabled 9 min to Allandale Waterfront.
const clock = (iso: string) => new Date(`${iso}-05:00`);
const swift = (iso: string) => encodeSwiftDate(clock(iso));
const at = (t: TestContext, iso: string) => t.mock.timers.enable({ apis: ["Date"], now: clock(iso) });
const codes = ["UN", "DW", "RU", "MP", "KC", "AU", "NE", "EA", "BD", "BA", "AD"];
const times = ["2026-11-25T22:24", "2026-11-25T22:43", "2026-11-25T22:53", "2026-11-25T22:57", "2026-11-25T23:05",
  "2026-11-25T23:15", "2026-11-25T23:23", "2026-11-25T23:27", "2026-11-25T23:37", "2026-11-25T23:58", "2026-11-26T00:07"];

const payload = {
  id: "save|6935|BR|UN-AD|1", routeLabel: "Union → Allandale Waterfront", fromCode: "UN", toCode: "AD",
  fromName: "Union Station GO", toName: "Allandale Waterfront GO", departureDate: swift("2026-11-25T22:24:00"),
  arrivalDate: swift("2026-11-26T00:07:00"), lineName: "Barrie", lineCode: "BR", tripNumber: "6935",
  platformText: null, statusLabel: "Delayed", statusDetail: "+5m", stopCodes: codes,
} as TripReminderPayload;

const schedule = { Trips: [{ Stops: codes.map((Code, i) => {
  const t = times[i].replace("T", " ") + ":00";
  return { Code, ArrivalTime: { Scheduled: t }, DepartureTime: { Scheduled: t } };
}) }] };

const previous = (over: Partial<ContentState> = {}) => ({
  departureDate: payload.departureDate, arrivalDate: swift("2026-11-26T00:12:00"), statusLabel: "Delayed",
  statusDetail: "+5m", stopCodes: codes, lastPassedIndex: 9, nextStopCode: "AD", prevStopCode: "BA",
  stopPlatforms: {}, fromPlatformText: null, toPlatformText: null, isInMotion: true, atStationCode: null,
  atStationName: null, ...over,
}) as unknown as ContentState;

const train = (over: Record<string, unknown>) => ({
  TripNumber: "6935", LineCode: "BR", LastStopCode: "AD", PrevStopCode: "BA", NextStopCode: "AD",
  IsInMotion: true, DelaySeconds: 292, Latitude: 44.36, Longitude: -79.697, ...over,
});

const feeds = (trains: unknown[]): GOFeedSources => ({
  nextService: async () => ({ NextService: { Lines: [] } }),
  tripSchedule: async () => schedule,
  activeTrains: async () => ({ Trips: { Trip: trains } }),
  unionDepartures: async () => null,
});

test("the timetable's spare minutes into the last station come off the delay", () => {
  const stopTimes = times.map(t => swift(`${t}:00`));
  // 540 s timetabled, about 302 s fastest run for 5.5 km: 292 s late arrives on time.
  assert.ok(terminalRecoveredDelaySeconds(292, codes, stopTimes, "AD", "AD") < 60);
  assert.equal(Math.round(terminalRecoveredDelaySeconds(900, codes, stopTimes, "AD", "AD")), 663);
  // Riding to a stop before the train's last one, or into Union: GO's delay stands.
  assert.equal(terminalRecoveredDelaySeconds(292, codes.slice(0, 10), stopTimes.slice(0, 10), "BA", "AD"), 292);
  assert.equal(terminalRecoveredDelaySeconds(292, ["EX", "UN"], [0, 600], "UN", "UN"), 292);
  assert.equal(terminalRecoveredDelaySeconds(292, codes, undefined, "AD", "AD"), 292);
});

test("arrival at a last station: near it, or gone from the feed after the stop before", () => {
  const base = { toCode: "AD", tripLastStopCode: "AD", previousNextStopCode: "AD", previousStatusLabel: "Delayed",
    scheduledArrival: 1000, now: 900 };
  assert.equal(terminalArrivalReached({ ...base, trainPresent: true, trainDistanceKm: 0.2 }), true);
  assert.equal(terminalArrivalReached({ ...base, trainPresent: true, trainDistanceKm: 2 }), false);
  assert.equal(terminalArrivalReached({ ...base, trainPresent: false, trainDistanceKm: null }), true);
  assert.equal(terminalArrivalReached({ ...base, trainPresent: false, trainDistanceKm: null, previousNextStopCode: "BA" }), false);
  assert.equal(terminalArrivalReached({ ...base, trainPresent: false, trainDistanceKm: null, now: 0 }), false);
  assert.equal(terminalArrivalReached({ ...base, trainPresent: true, trainDistanceKm: 0.1, tripLastStopCode: "BA" }), false);
  assert.equal(terminalArrivalReached({ ...base, trainPresent: false, trainDistanceKm: null, previousStatusLabel: "Cancelled" }), false);
});

test("6935 leaving Barrie South shows Allandale on time, not 4 min late", async (t) => {
  at(t, "2026-11-26T00:04:00");
  const snap = await refreshTripSnapshot(payload, previous(), feeds([train({})]));
  assert.equal(snap.statusLabel, "Departed");
  assert.equal(snap.statusDetail, null);
  assert.equal(snap.arrivalDate, swift("2026-11-26T00:07:00"));
});

test("6935 pulling into Allandale Waterfront is Arrived at that moment, and stays put", async (t) => {
  at(t, "2026-11-26T00:06:10");
  const near = await refreshTripSnapshot(payload, previous(),
    feeds([train({ Latitude: 44.3880, Longitude: -79.6905, DelaySeconds: 240 })]));
  assert.equal(near.statusLabel, "Arrived");
  assert.equal(near.arrivalDate, swift("2026-11-26T00:06:10"));

  t.mock.timers.setTime(clock("2026-11-26T00:07:30").getTime());
  const later = await refreshTripSnapshot(payload, previous({ statusLabel: "Arrived", arrivalDate: near.arrivalDate }), feeds([]));
  assert.equal(later.statusLabel, "Arrived");
  assert.equal(later.arrivalDate, near.arrivalDate);
});

test("6935 dropping out of the feed after Barrie South is Arrived, not tracking unavailable", async (t) => {
  at(t, "2026-11-26T00:06:30");
  const snap = await refreshTripSnapshot(payload, previous(), feeds([]));
  assert.equal(snap.statusLabel, "Arrived");
  assert.equal(snap.hasLiveUpdate, true);
  assert.equal(snap.arrivalDate, swift("2026-11-26T00:06:30"));
});
