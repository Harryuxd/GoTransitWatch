import assert from "node:assert/strict";
import { test } from "node:test";
import { serviceMinutes, stationToday, summarizeLineSchedules, trainLineVariants } from "../lib/station-schedule.js";
import { summarizeServiceDay } from "../lib/station-observations.js";
import { storeTodaySchedule } from "../lib/station-dashboard.js";

const day = "2026-11-10";
const stop = (Code: string, Time: string) => ({ Code, Order: 1, Time, IsMajor: false });
const line = (Code: string, trips: Array<{ Number: string; Stops: unknown[] }>) => ({ Lines: { Line: [{ Code, Direction: "W", Trip: trips }] } });
const known = new Set(["UN", "MI", "BR"]);

test("only train variants are fetched, once per line and direction", () => {
  const variants = trainLineVariants({ AllLines: { Line: [
    { Code: "LW", IsTrain: true, Variant: [{ Direction: "E" }, { Direction: "W" }, { Direction: "W" }] },
    { Code: "12", IsTrain: false, IsBus: true, Variant: [{ Direction: "E" }] },
  ] } });
  assert.deepEqual(variants, [{ lineCode: "LW", direction: "E" }, { lineCode: "LW", direction: "W" }]);
  assert.throws(() => trainLineVariants({ Metadata: { ErrorCode: "401" } }));
});

test("each scheduled trip counts once per known station, keeping after-midnight runs in the day", () => {
  const schedule = summarizeLineSchedules([
    line("LW", [
      { Number: "1005", Stops: [stop("UN", "2026-11-10 06:10:00"), stop("MI", "2026-11-10 06:24:00"), stop("ZZ", "2026-11-10 06:30:00")] },
      { Number: "1639", Stops: [stop("UN", "2026-11-11 00:40:00"), stop("MI", "2026-11-11 00:54:00")] },
    ]),
    line("LW", [{ Number: "1005", Stops: [stop("UN", "2026-11-10 06:10:00")] }]),
    line("GT", [{ Number: "3539", Stops: [stop("UN", "2026-11-10 23:00:00"), stop("BR", "2026-11-10 23:40:00"), stop("BR", "2026-11-09 23:40:00")] }]),
  ], day, known);
  assert.deepEqual(schedule.stations.UN, { times: [370, 1380, 1480], lines: { LW: 2, KI: 1 } });
  assert.deepEqual(schedule.stations.MI.times, [384, 1494]);
  assert.equal(schedule.stations.ZZ, undefined);
  assert.throws(() => summarizeLineSchedules([{ Lines: null }], day, known));

  // 01:00 Toronto on Nov 11 (EST) is still the Nov 10 service day.
  assert.equal(serviceMinutes(new Date("2026-11-11T06:00:00Z")), 1500);
  assert.deepEqual(stationToday(schedule, "UN", 2, new Date("2026-11-11T04:30:00Z")), { scheduled: 3, scheduledSoFar: 2, observed: 2 });
  assert.deepEqual(stationToday(null, "UN", 5), { scheduled: null, scheduledSoFar: null, observed: 5 });
  assert.deepEqual(summarizeServiceDay([], day, new Date(), schedule).scheduled?.UN, { trips: 3, lines: { LW: 2, KI: 1 } });
});

test("the day's schedule is fetched once and failures back off", async () => {
  const store = new Map<string, unknown>([["station-dashboard:v1:schedule:2026-11-10", { stations: {} }]]);
  const client = {
    exists: async (key: string) => (store.has(key) ? 1 : 0),
    set: async (key: string, value: unknown, opts?: { nx?: boolean }) => {
      if (opts?.nx && store.has(key)) return null;
      store.set(key, value); return "OK";
    },
  };
  assert.equal(await storeTodaySchedule(client as never, new Date("2026-11-10T22:00:00Z")), false);
  store.delete("station-dashboard:v1:schedule:2026-11-10");
  store.set("station-dashboard:v1:schedule-cadence", "1");
  assert.equal(await storeTodaySchedule(client as never, new Date("2026-11-10T22:00:00Z")), false);
});
