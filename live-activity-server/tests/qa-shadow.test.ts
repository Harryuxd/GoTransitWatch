import assert from "node:assert/strict";
import { test } from "node:test";
import {
  classifyAlert,
  clock,
  DEFAULT_QA_CONFIG,
  discordSummary,
  evaluateTrip,
  glancePosition,
  monotonicPositions,
  platformTokens,
  qaConfigFromEnv,
  qaLineVariants,
  sampleTrips,
  serviceMinuteToSwift,
  summarizeDay,
  type QAAlert,
  type QAPlan,
  type QADaySummary,
  type QATick,
  type QATripPlan,
} from "../lib/qa-shadow.js";
import { nextServiceRows, qaKeys, runShadowQATick, sharedFeeds, type QAStore } from "../lib/qa-runner.js";
import { encodeSwiftDate, torontoParts } from "../lib/swift-date.js";
import { attentionUpdate } from "../lib/attention-policy.js";
import type { ContentState } from "../lib/types.js";
import registerFixture from "../fixtures/register-smoke.json";

const T0 = encodeSwiftDate(new Date("2026-11-11T22:00:00Z"));

function plan(stops: string[], boardIndex: number, overrides: Partial<QATripPlan> = {}): QATripPlan {
  const mode = overrides.mode ?? "train";
  return {
    id: "T3760", mode, lineCode: "KI", direction: "E", tripNumber: "3760", bucket: "pm-peak",
    stops, boardIndex,
    payload: {
      id: "qa", routeLabel: `${stops[boardIndex]} → ${stops.at(-1)}`, fromCode: stops[boardIndex], toCode: stops.at(-1)!,
      fromName: stops[boardIndex], toName: stops.at(-1)!, departureDate: T0, arrivalDate: T0 + 40 * 60,
      lineName: "Kitchener", lineCode: "KI", tripNumber: "3760", platformText: null, statusLabel: "On Time",
      statusDetail: null, mode, stopCodes: stops.slice(boardIndex),
    },
    ...overrides,
  };
}

function tick(minute: number, overrides: Partial<QATick> = {}): QATick {
  return {
    t: T0 + minute * 60, status: "On Time", detail: null, dep: T0, arr: T0 + 40 * 60, platform: null, confirmed: null,
    last: -1, nextStop: null, phase: "pre", push: true, ended: false, live: true, stopTimes: true,
    glance: null, ns: null, union: null, sched: null, ...overrides,
  };
}

const glance = (at: string | null, prev: string | null, next: string | null, moving: boolean | null = true) =>
  ({ at, prev, next, moving, delay: 240 });

const kitchenerEast = ["GE", "MO", "BR", "BE", "MA", "ET", "WE", "MD", "BL", "UN"];
const rules = (findings: Array<{ rule: string; severity: string }>) => findings.map(f => `${f.rule}:${f.severity}`);

test("3760: Departed shown while the late train was still approaching the boarding stop fails", () => {
  const trip = plan(kitchenerEast, 2);
  const ticks = [
    tick(-2, { glance: glance(null, "MO", "BR") }),
    tick(0, { phase: "onboard", last: 0, nextStop: "BE", glance: glance(null, "MO", "BR") }),
    tick(2, { phase: "onboard", last: 0, nextStop: "BE", glance: glance("BR", "MO", "BE", false) }),
    tick(4, { phase: "onboard", last: 0, nextStop: "BE", glance: glance(null, "BR", "BE") }),
  ];
  const result = evaluateTrip(trip, ticks);
  assert.equal(result.verdict, "fail");
  const finding = result.findings.find(f => f.rule === "departed-early");
  assert.equal(finding?.severity, "fail");
  assert.match(finding!.message, /short of BR/);
  assert.match(finding!.message, /4 min later/);
  assert.equal(result.stats.trainLeftAt, T0 + 240);
});

test("3760 fixed: a delayed departure held until GO shows the train past the stop passes", () => {
  const trip = plan(kitchenerEast, 2);
  const late = T0 + 240;
  const ticks = [
    tick(-2, { status: "Delayed", detail: "+4m", dep: late, glance: glance(null, "MO", "BR") }),
    tick(0, { status: "Delayed", detail: "+4m", dep: late, glance: glance(null, "MO", "BR") }),
    tick(3, { status: "Delayed", detail: "+4m", dep: late, glance: glance("BR", "MO", "BE", false) }),
    tick(5, { status: "Delayed", detail: "+4m", dep: late, phase: "onboard", last: 0, nextStop: "BE", glance: glance(null, "BR", "BE") }),
  ];
  const result = evaluateTrip(trip, ticks);
  assert.deepEqual(rules(result.findings).filter(r => !r.startsWith("platform")), []);
});

test("a departure time left in the past while the train waits short of the stop is flagged", () => {
  const trip = plan(kitchenerEast, 2);
  const ticks = [0, 3, 6].map(m => tick(m, { glance: glance(null, "MO", "BR") }));
  const finding = evaluateTrip(trip, ticks).findings.find(f => f.rule === "departure-time-passed");
  assert.equal(finding?.severity, "fail");
  assert.match(finding!.message, /6 min past/);
});

test("a card departure earlier than GO's NextService prediction is flagged", () => {
  const trip = plan(kitchenerEast, 2);
  const ns = { sched: T0, computed: T0 + 360, status: null, platform: null, actual: null };
  const finding = evaluateTrip(trip, [tick(-5, { ns }), tick(-4, { ns })]).findings.find(f => f.rule === "departure-prediction");
  assert.equal(finding?.severity, "fail");
  assert.match(finding!.message, /6 min earlier, 2 tick/);
});

test("3625: Next stop Mount Dennis while the train stands at Bloor fails; matching position passes", () => {
  const trip = plan(["UN", "BL", "MD", "WE"], 0, { tripNumber: "3625" });
  const atBloor = glance("BL", "UN", "MD", false);
  const ahead = evaluateTrip(trip, [
    tick(5, { phase: "onboard", last: 1, nextStop: "MD", glance: atBloor }),
    tick(6, { phase: "onboard", last: 1, nextStop: "MD", glance: atBloor }),
  ]);
  const finding = ahead.findings.find(f => f.rule === "next-stop-ahead");
  assert.equal(finding?.severity, "fail");
  assert.match(finding!.message, /showed MD while the train was at BL/);

  const fine = evaluateTrip(trip, [
    tick(5, { phase: "onboard", last: 0, nextStop: "BL", glance: atBloor }),
    tick(6, { phase: "onboard", last: 1, nextStop: "MD", glance: glance(null, "BL", "MD") }),
  ]);
  assert.equal(fine.findings.some(f => f.rule === "next-stop-ahead"), false);

  // One flapping tick, one stop ahead, is only a warning.
  const flap = evaluateTrip(trip, [tick(5, { phase: "onboard", last: 1, nextStop: "MD", glance: atBloor })]);
  assert.equal(flap.findings.find(f => f.rule === "next-stop-ahead")?.severity, "warn");
});

/** 3012 (Nov 16): GO's glance froze between Mount Dennis and Bloor while the train went on to Union. */
test("3012: a frozen moving glance does not make a correct Next stop look ahead", () => {
  const trip = plan(["ET", "WE", "MD", "BL", "UN"], 0, { tripNumber: "3012" });
  const stuck = { at: null, prev: "MD", next: "BL", moving: true, delay: 36 };
  const result = evaluateTrip(trip, [
    tick(13, { phase: "onboard", last: 2, nextStop: "BL", glance: { ...stuck, delay: 53 } }),
    tick(14, { phase: "onboard", last: 2, nextStop: "BL", glance: stuck }),
    tick(15, { phase: "onboard", last: 3, nextStop: "UN", glance: stuck }),
    tick(16, { phase: "onboard", last: 3, nextStop: "UN", glance: stuck }),
    tick(17, { phase: "onboard", last: 3, nextStop: "UN", glance: stuck }),
    tick(18, { phase: "onboard", last: 3, nextStop: "UN", glance: { at: null, prev: "PAWE", next: "STWE", moving: true, delay: 97 } }),
  ]);
  assert.equal(result.findings.some(f => f.rule === "next-stop-ahead"), false);

  // A glance that keeps updating still catches a card that runs ahead.
  const live = evaluateTrip(trip, [
    tick(15, { phase: "onboard", last: 3, nextStop: "UN", glance: { ...stuck, delay: 40 } }),
    tick(16, { phase: "onboard", last: 3, nextStop: "UN", glance: { ...stuck, delay: 44 } }),
  ]);
  assert.equal(live.findings.find(f => f.rule === "next-stop-ahead")?.severity, "fail");
});

test("Union 5 & 6 collapsed to P5 fails; the shared platform passes", () => {
  const trip = plan(["UN", "BL", "MD", "WE"], 0, { tripNumber: "3625" });
  const atUnion = glance("UN", null, "BL", false);
  const collapsed = evaluateTrip(trip, [
    tick(-5, { platform: "Platform 5", union: "5 & 6", glance: atUnion }),
    tick(-1, { platform: "Platform 5", union: "5 & 6", glance: atUnion }),
  ]);
  const finding = collapsed.findings.find(f => f.rule === "platform");
  assert.equal(finding?.severity, "fail");
  assert.match(finding!.message, /Shared platform collapsed/);
  assert.equal(collapsed.stats.platformTruth, "5 & 6");

  const shared = evaluateTrip(trip, [tick(-1, { platform: "Platform 5 & 6", union: "5 & 6", glance: atUnion })]);
  assert.equal(shared.findings.some(f => f.rule === "platform" && f.severity === "fail"), false);
  assert.deepEqual(platformTokens("P5 | P6"), ["5", "6"]);
  assert.deepEqual(platformTokens("Platform 5 · was 4"), ["5"]);
  assert.deepEqual(platformTokens("Platform 10 & 11 · Scheduled"), ["10", "11"]);
});

test("15570: a bus card with no push for minutes before departure fails; per-minute pushes pass", () => {
  const trip = plan(["02300", "00141"], 0, { id: "B15570", mode: "bus", tripNumber: "15570" });
  const frozen = evaluateTrip(trip, [
    tick(-20, { status: "Live tracking unavailable" }),
    ...[-19, -18, -17, -16].map(m => tick(m, { status: "Live tracking unavailable", push: false })),
  ]);
  const finding = frozen.findings.find(f => f.rule === "stale-updates");
  assert.equal(finding?.severity, "fail");
  assert.match(finding!.message, /bus countdown text would freeze/);

  const healthy = evaluateTrip(trip, [-20, -19, -18, -17, -16].map(m => tick(m, { status: "Live tracking unavailable" })));
  assert.equal(healthy.verdict, "pass");

  const lagging = evaluateTrip(trip, [tick(-5, { ns: { sched: T0, computed: T0 + 360, status: null, platform: null, actual: null } })]);
  assert.equal(lagging.findings.find(f => f.rule === "bus-times-stale")?.severity, "warn");
});

test("a late arrival shown as on time fails the ETA and delay rules", () => {
  const trip = plan(["UN", "BL", "MD", "WE"], 0);
  const arrive = T0 + 48 * 60;
  const ticks = [
    tick(0, { glance: glance("UN", null, "BL", false) }),
    tick(30, { phase: "onboard", last: 1, nextStop: "MD", glance: glance(null, "BL", "MD") }),
    tick(48, { phase: "arrived", last: 3, status: "Arrived", glance: glance("WE", "MD", null, false) }),
  ];
  const result = evaluateTrip(trip, ticks);
  assert.equal(result.stats.actualArrivalAt, arrive);
  assert.equal(result.stats.arrivalDelayMinutes, 8);
  assert.deepEqual(rules(result.findings).filter(r => r.startsWith("arrival") || r.startsWith("delay")), ["arrival-eta:fail", "delay-label:fail"]);
});

test("ending the Live Activity while the train is still en route fails", () => {
  const trip = plan(["UN", "BL", "MD", "WE"], 0);
  const result = evaluateTrip(trip, [
    tick(42, { ended: true, glance: glance(null, "BL", "MD") }),
    tick(47, { ended: true, glance: glance("WE", "MD", null, false) }),
  ]);
  assert.match(result.findings.find(f => f.rule === "ended-before-arrival")!.message, /2 stop\(s\) from WE/);
});

test("a train GO never published is inconclusive, not a pass", () => {
  const result = evaluateTrip(plan(["UN", "BL"], 0), [tick(-10), tick(-9)]);
  assert.equal(result.verdict, "inconclusive");
  assert.equal(glancePosition(["UN", "BL", "MD"], glance(null, "UN", "MD")), 0.5);
  assert.equal(glancePosition(["UN", "BL", "MD"], glance(null, "BATH", "MD")), null);
  assert.deepEqual(nextServiceRows({ NextService: { Lines: [{ StopCode: "UN", TripNumber: "1031" }] } }).map(r => r.TripNumber), ["1031"]);
});

test("Milton's stuck Prev=ME is not read as the train going backwards (2724, Nov 13)", () => {
  // ML LI ME SR ER: at SR (3), then a Prev-only "between ME and SR" (2.5) is stale.
  assert.deepEqual(monotonicPositions([2.5, 3, 2.5, null, 4, 2.5, 4.5]), [2.5, 3, null, null, 4, null, 4.5]);
});

const linesFixture = { AllLines: { Line: [
  { Code: "LW", Name: "Lakeshore West", IsTrain: true, Variant: [{ Direction: "E" }, { Direction: "W" }] },
  { Code: "40", Name: "Hamilton - Richmond Hill", IsTrain: false, IsBus: true, Variant: [{ Direction: "E" }] },
  { Code: "12", Name: "Niagara", IsTrain: false, IsBus: true, Variant: [{ Direction: "E" }] },
] } };

const at = (hhmm: string) => `2026-11-12 ${hhmm}:00`;
const schedule = (code: string, direction: string, trips: Array<[string, string[], string[]]>) => ({ Lines: { Line: [{ Code: code, Direction: direction,
  Trip: trips.map(([Number, codes, times]) => ({ Number, Stops: codes.map((Code, i) => ({ Code, Time: at(times[i]) })) })) }] } });

function fixtureSchedules() {
  const variants = qaLineVariants(linesFixture, ["40"]);
  const byKey: Record<string, unknown> = {
    "LW|W": schedule("LW", "W", [
      ["1007", ["UN", "EX", "MI", "PO", "AL"], ["07:00", "07:05", "07:12", "07:25", "08:00"]],
      ["1012", ["UN", "EX", "MI", "PO", "AL"], ["12:00", "12:05", "12:12", "12:25", "13:00"]],
      ["1017", ["UN", "EX", "MI", "PO", "AL"], ["17:00", "17:05", "17:12", "17:25", "18:00"]],
      ["1021", ["UN", "EX", "MI", "PO", "AL"], ["21:00", "21:05", "21:12", "21:25", "22:00"]],
    ]),
    "LW|E": schedule("LW", "E", [
      ["1004", ["AL", "BU", "OA", "PO", "MI", "UN"], ["06:30", "06:37", "06:50", "07:05", "07:15", "07:30"]],
      ["1016", ["AL", "BU", "OA", "PO", "MI", "UN"], ["16:30", "16:37", "16:50", "17:05", "17:15", "17:30"]],
    ]),
    "40|E": schedule("40", "E", [["40144", ["00141", "01002", "00128"], ["06:45", "07:30", "09:10"]]]),
  };
  return variants.map(variant => ({ variant, schedule: byKey[`${variant.lineCode}|${variant.direction}`] }));
}

test("sampling covers every train direction across buckets, deterministic per day and seed", () => {
  const variants = qaLineVariants(linesFixture, ["40"]);
  assert.deepEqual(variants.map(v => `${v.lineCode}${v.direction}:${v.mode}`), ["40E:bus", "LWE:train", "LWW:train"]);
  const input = fixtureSchedules();
  const day = sampleTrips("2026-11-12", input, DEFAULT_QA_CONFIG);
  assert.deepEqual(sampleTrips("2026-11-12", input, DEFAULT_QA_CONFIG).map(t => t.id), day.map(t => t.id));
  assert.equal(day.filter(t => t.mode === "bus").length, 1);
  for (const direction of ["E", "W"]) {
    const trips = day.filter(t => t.lineCode === "LW" && t.direction === direction);
    assert.equal(trips.length, 2);
    assert.notEqual(trips[0].bucket, trips[1].bucket);
  }
  const outbound = day.find(t => t.direction === "W")!;
  assert.equal(outbound.payload.fromCode, "UN");
  assert.equal(outbound.payload.toCode, "AL");
  const inbound = day.find(t => t.lineCode === "LW" && t.direction === "E")!;
  assert.equal(inbound.boardIndex, 2);
  assert.deepEqual(inbound.payload.stopCodes, ["OA", "PO", "MI", "UN"]);
  const bus = day.find(t => t.mode === "bus")!;
  assert.equal(bus.payload.mode, "bus");
  assert.equal(bus.id, "B40144");

  const days = ["2026-11-12", "2026-11-13", "2026-11-14", "2026-11-15"].map(d => sampleTrips(d, input, DEFAULT_QA_CONFIG).map(t => t.id).sort().join());
  assert.ok(new Set(days).size > 1, "selection rotates across days");
  assert.deepEqual(qaConfigFromEnv({ QA_BUS_ROUTES: "", QA_MAX_ACTIVE: "0", QA_TRAIN_TRIPS_PER_DIRECTION: "9" }),
    { ...DEFAULT_QA_CONFIG, busRoutes: [], maxActive: 1, trainTripsPerDirection: 4 });
});

class MemoryStore implements QAStore {
  data = new Map<string, unknown>();
  private clone = <T>(v: T): T => (v === undefined ? v : JSON.parse(JSON.stringify(v)));
  async get<T>(key: string) { return (this.data.has(key) ? this.clone(this.data.get(key)) : null) as T | null; }
  async set(key: string, value: unknown, opts?: { nx?: boolean }) {
    if (opts?.nx && this.data.has(key)) return null;
    this.data.set(key, this.clone(value)); return "OK";
  }
  async hgetall<T>(key: string) { return (this.data.has(key) ? this.clone(this.data.get(key)) : null) as T | null; }
  async hset(key: string, values: Record<string, unknown>) {
    this.data.set(key, { ...(this.data.get(key) as object ?? {}), ...this.clone(values) }); return 1;
  }
  async rpush(key: string, ...values: unknown[]) {
    const list = (this.data.get(key) as unknown[] | undefined) ?? [];
    list.push(...this.clone(values)); this.data.set(key, list); return list.length;
  }
  async lrange<T>(key: string) { return this.clone((this.data.get(key) as T[] | undefined) ?? []); }
  async expire() { return 1; }
}

test("shadow tick runs the real refresh path once per feed, records, then grades and summarizes", async (t) => {
  const real = new Date();
  const hour = torontoParts(real).hour;
  if (hour >= 3 && hour < 5) { t.skip("service-day rollover window"); return; }
  const clockAt = (offsetMin: number) => {
    const p = torontoParts(new Date(real.getTime() + offsetMin * 60_000));
    const pad = (n: number) => String(n).padStart(2, "0");
    return `${p.year}-${pad(p.month)}-${pad(p.day)} ${pad(p.hour)}:${pad(p.minute)}:00`;
  };
  const stops = [["UN", 5], ["EX", 10], ["MI", 16], ["AL", 50]] as const;
  const lineSchedule = { Lines: { Line: [{ Code: "LW", Direction: "W", Trip: [{ Number: "1999", Stops: stops.map(([Code, m]) => ({ Code, Time: clockAt(m) })) }] }] } };
  const calls: string[] = [];
  const feeds = {
    activeTrains: async () => { calls.push("glance"); return { Trips: { Trip: [{ TripNumber: "1999", LineCode: "LW", AtStationCode: "UN", IsInMotion: false, DelaySeconds: 0 }] } }; },
    nextService: async (code: string) => { calls.push(`ns:${code}`); return { NextService: { StopCode: code, Lines: [{ Trip: [{ TripNumber: "1999", LineCode: "LW", ScheduledDepartureTime: clockAt(5), ComputedDepartureTime: clockAt(5), ScheduledPlatform: "5", ActualPlatform: "5" }] }] } }; },
    unionDepartures: async () => { calls.push("union"); return { AllDepartures: { Trip: [{ TripNumber: "1999", Platform: "5 & 6" }] } }; },
    tripSchedule: async () => { calls.push("trip"); return { Trips: [{ Stops: stops.map(([Code, m]) => ({ Code, DepartureTime: { Scheduled: clockAt(m) }, ArrivalTime: { Scheduled: clockAt(m) }, Track: { Scheduled: "5", Actual: "5" } })) }] }; },
  };
  const store = new MemoryStore();
  const notified: unknown[] = [];
  const deps = {
    store, feeds, config: { ...DEFAULT_QA_CONFIG, busRoutes: [] },
    fetchAllLines: async () => ({ AllLines: { Line: [{ Code: "LW", Name: "Lakeshore West", IsTrain: true, Variant: [{ Direction: "W" }] }] } }),
    fetchLineSchedule: async () => lineSchedule,
    notify: async (summary: unknown) => { notified.push(summary); },
  };

  const planned = await runShadowQATick(deps, new Date(real.getTime() - 40 * 60_000));
  assert.equal(planned.recorded, 0);
  const day = planned.day!;
  assert.equal((await store.get<{ trips: unknown[] }>(qaKeys.plan(day)))?.trips.length, 1);

  store.data.delete("qa:v1:cadence");
  const live = await runShadowQATick(deps, real);
  assert.equal(live.recorded, 1);
  assert.equal(live.requests, 4);
  assert.deepEqual(calls.sort(), ["glance", "ns:UN", "trip", "union"]);
  const [recorded] = await store.lrange<QATick>(qaKeys.ticks(day, "T1999"), 0, -1);
  assert.equal(recorded.platform, "Platform 5 & 6");
  assert.equal(recorded.union, "5 & 6");
  assert.equal(recorded.push, true);
  assert.equal(recorded.phase, "pre");
  assert.equal(recorded.glance?.at, "UN");

  assert.equal((await runShadowQATick(deps, real)).skipped, "cadence");
  store.data.delete("qa:v1:cadence");
  const done = await runShadowQATick(deps, new Date(real.getTime() + 3 * 3600_000));
  assert.equal(done.finalized, 1);
  const results = await store.hgetall<Record<string, { verdict: string; findings: Array<{ rule: string; severity: string }> }>>(qaKeys.results(day));
  assert.equal(results?.T1999.findings.some(f => f.rule === "platform" && f.severity === "fail"), false);
  assert.equal(notified.length, 1);
  assert.ok(await store.get(qaKeys.summary(day)));
});

test("shared feeds fetch each source once per tick", async () => {
  let n = 0;
  const shared = sharedFeeds({
    activeTrains: async () => ++n, nextService: async () => ++n, unionDepartures: async () => ++n, tripSchedule: async () => ++n,
  });
  await Promise.all([shared.activeTrains(), shared.activeTrains(), shared.nextService("UN"), shared.nextService("UN"), shared.nextService("BL"), shared.tripSchedule(T0, "1"), shared.tripSchedule(T0, "1")]);
  assert.equal(shared.requests(), 4);
});

test("QA window env: HH:MM Toronto, unset keeps the full-day default", () => {
  assert.equal(qaConfigFromEnv({}).window, null);
  assert.deepEqual(qaConfigFromEnv({ QA_WINDOW_END: "09:30" }).window, { start: null, end: 570 });
  assert.deepEqual(qaConfigFromEnv({ QA_WINDOW_START: "6:15", QA_WINDOW_END: "25:10" }).window, { start: 375, end: 1510 });
  assert.equal(qaConfigFromEnv({ QA_WINDOW_END: "9h30" }).window, null);
  assert.deepEqual(qaConfigFromEnv({ QA_WINDOW_START: "10:00", QA_WINDOW_END: "09:30" }).window, { start: 600, end: null });
  assert.equal(serviceMinuteToSwift("2026-11-13", 570), encodeSwiftDate(new Date("2026-11-13T14:30:00Z")));
  assert.equal(serviceMinuteToSwift("2026-11-13", 1510), encodeSwiftDate(new Date("2026-11-14T06:10:00Z")));
});

const day13 = (hhmm: string) => `2026-11-13 ${hhmm}:00`;
const morningSchedule = { Lines: { Line: [{ Code: "LW", Direction: "W", Trip: ([
  ["1000", "02:10", "03:00"],
  ["1001", "04:20", "05:10"],
  ["1003", "06:00", "06:50"],
  ["1005", "08:30", "09:15"],
  ["1007", "09:00", "09:25"],
  ["1009", "09:10", "09:40"],
] as const).map(([Number, dep, arr]) => ({ Number, Stops: [{ Code: "UN", Time: day13(dep) }, { Code: "AL", Time: day13(arr) }] })) }] } };
const morningVariant = { lineCode: "LW", direction: "W", mode: "train" as const, name: "Lakeshore West" };

test("windowed sampling keeps trips tracked entirely inside the window, spread across it", () => {
  const config = { ...DEFAULT_QA_CONFIG, window: { start: null, end: 570 } };
  const input = [{ variant: morningVariant, schedule: morningSchedule }];
  const ids = (picked: QATripPlan[]) => picked.map(t => t.tripNumber);
  // 1007 arrives 09:25 (+10 min grace passes 09:30) and 1009 arrives after 09:30.
  const all = sampleTrips("2026-11-13", input, { ...config, trainTripsPerDirection: 4 });
  assert.deepEqual(ids(all), ["1000", "1001", "1003", "1005"]);
  assert.equal(all[0].bucket, "early");
  // Planned at 02:05: 1000's tracking would already have started, so it is not eligible.
  const notBefore = encodeSwiftDate(new Date("2026-11-13T07:05:00Z"));
  const two = sampleTrips("2026-11-13", input, config, notBefore);
  assert.equal(two.length, 2);
  assert.ok(["1001", "1003"].includes(two[0].tripNumber) && ["1003", "1005"].includes(two[1].tripNumber), "one pick from each half");
  assert.notEqual(two[0].tripNumber, two[1].tripNumber);
  assert.deepEqual(ids(sampleTrips("2026-11-13", input, { ...config, window: { start: 360, end: 570 } })), ["1003", "1005"]);
  // Default config ignores the window entirely.
  assert.ok(sampleTrips("2026-11-13", input, DEFAULT_QA_CONFIG).every(t => t.bucket !== "early"));
});

test("windowed day is planned at 02:00 with no late skips, and summarizes at the window end", async () => {
  const store = new MemoryStore();
  await store.set(qaKeys.summary("2026-11-12"), { day: "2026-11-12" });
  const empty = {
    activeTrains: async () => ({ Trips: { Trip: [] } }),
    nextService: async (code: string) => ({ NextService: { StopCode: code, Lines: [] } }),
    unionDepartures: async () => ({ AllDepartures: { Trip: [] } }),
    tripSchedule: async () => ({ Trips: [] }),
  };
  const notified: QADaySummary[] = [];
  const deps = (window: { start: number | null; end: number | null } | null) => ({
    store, feeds: empty,
    config: { ...DEFAULT_QA_CONFIG, busRoutes: [], trainTripsPerDirection: 4, window },
    fetchAllLines: async () => ({ AllLines: { Line: [{ Code: "LW", Name: "Lakeshore West", IsTrain: true, Variant: [{ Direction: "W" }] }] } }),
    fetchLineSchedule: async (date: string) => (date === "20261113" ? morningSchedule : { Lines: { Line: [] } }),
    notify: async (summary: QADaySummary) => { notified.push(summary); },
  });
  const run = async (iso: string, window: { start: number | null; end: number | null } | null = { start: null, end: 570 }) => {
    store.data.delete("qa:v1:cadence");
    return runShadowQATick(deps(window), new Date(iso));
  };

  // 01:30 is before planning opens; the default config never plans ahead.
  await run("2026-11-13T06:30:00Z");
  await run("2026-11-13T07:05:00Z", null);
  assert.equal(await store.get(qaKeys.plan("2026-11-13")), null);

  await run("2026-11-13T07:05:00Z");
  const planned = await store.get<QAPlan>(qaKeys.plan("2026-11-13"));
  assert.deepEqual(planned?.trips.map(t => t.tripNumber), ["1001", "1003", "1005"]);
  assert.deepEqual(planned?.config.window, { start: null, end: 570 });
  assert.equal(Object.values(await store.hgetall<Record<string, { skipped?: boolean }>>(qaKeys.state("2026-11-13")) ?? {}).filter(s => s.skipped).length, 0);

  // 03:55, still service day 11-12 by the clock: 1001 (04:20) is already being shadowed.
  const early = await run("2026-11-13T08:55:00Z");
  assert.equal(early.day, "2026-11-12");
  assert.equal(early.recorded, 1);
  assert.equal((await store.lrange(qaKeys.ticks("2026-11-13", "T1001"), 0, -1)).length, 1);

  await run("2026-11-13T13:20:00Z");
  assert.equal(notified.length, 0);
  // 1005 is delayed past the window end; at 09:30 nothing new is shadowed and everything is graded.
  await store.hset(qaKeys.state("2026-11-13"), { T1005: { pushed: null, pushedAt: null, latestArrival: serviceMinuteToSwift("2026-11-13", 580), ticks: 3, done: false } });
  const atEnd = await run("2026-11-13T14:30:00Z");
  assert.equal(atEnd.recorded, 0);
  assert.equal(notified.length, 1);
  assert.equal(notified[0].day, "2026-11-13");
  assert.equal(notified[0].window, "first service–09:30");
  assert.equal(notified[0].skipped, 0);
  assert.equal(notified[0].evaluated, 3);
  assert.match(discordSummary(notified[0]), /^\*\*Shadow QA 2026-11-13 \(first service–09:30\)\*\*/);
  const results = await store.hgetall<Record<string, { findings: Array<{ rule: string }> }>>(qaKeys.results("2026-11-13"));
  assert.ok(results?.T1005.findings.some(f => f.rule === "window-end"));
  assert.ok(!results?.T1001.findings.some(f => f.rule === "window-end"));

  // After the window no new plan is made for the same day, and the next day waits for 02:00.
  await run("2026-11-13T16:00:00Z");
  assert.equal(notified.length, 1);
  assert.equal(await store.get(qaKeys.plan("2026-11-14")), null);
});

test("a plan saved without a window keeps grading to the last trip", async () => {
  const store = new MemoryStore();
  const legacy = { ...DEFAULT_QA_CONFIG } as Partial<typeof DEFAULT_QA_CONFIG>;
  delete legacy.window;
  const trip = plan(["UN", "BL"], 0, { id: "B47", tripNumber: "47", payload: { ...plan(["UN", "BL"], 0).payload, departureDate: serviceMinuteToSwift("2026-11-12", 1510), arrivalDate: serviceMinuteToSwift("2026-11-12", 1560) } });
  await store.set(qaKeys.plan("2026-11-12"), { version: 1, day: "2026-11-12", createdAt: "", config: legacy, missing: [], trips: [trip] });
  const notified: unknown[] = [];
  const deps = {
    store, feeds: { activeTrains: async () => null, nextService: async () => null, unionDepartures: async () => null, tripSchedule: async () => null },
    config: { ...DEFAULT_QA_CONFIG, window: { start: null, end: 570 } },
    fetchAllLines: async () => { throw new Error("offline"); }, fetchLineSchedule: async () => null,
    notify: async (s: unknown) => { notified.push(s); },
  };
  // 09:45 on the 12th: a window end for the legacy plan would have finalized it already.
  await runShadowQATick(deps, new Date("2026-11-12T14:45:00Z"));
  assert.equal(notified.length, 0);
  assert.equal(await store.get(qaKeys.summary("2026-11-12")), null);
});

const alert = (kind: QAAlert["kind"], title: string, extra: Partial<QAAlert> = {}): QAAlert =>
  ({ kind, title, body: "UN to WE", quiet: false, platform: null, delay: null, ...extra });
const platformAlert = (platform: string) => alert("platform", `Platform Changed: ${platform}`, { platform });
const delayAlert = (minutes: number) => alert("delay", `Delayed ${minutes}m`, { delay: minutes });
const notifRules = (findings: Array<{ rule: string; severity: string }>) =>
  rules(findings).filter(r => /alert/.test(r));

test("alerts from the real attentionUpdate classify by what they say", () => {
  const payload = { ...registerFixture.payload, fromCode: "UN", toCode: "NI", fromName: "UN", toName: "NI", lineName: "Lakeshore West", departureDate: 10000, arrivalDate: 17200 };
  const state = (changes: Partial<ContentState>): ContentState => ({
    ...registerFixture.contentState, departureDate: 10000, arrivalDate: 17200, statusLabel: "On Time", statusDetail: null,
    lastPassedIndex: -1, stopCodes: ["UN", "AL", "NI"], ...changes,
  } as ContentState);
  const changed = attentionUpdate(state({ fromPlatformText: "Platform 5" }), state({ fromPlatformText: "Platform 7" }), payload, {}, 9000).alert!;
  assert.deepEqual(classifyAlert(changed, payload), { kind: "platform", title: changed.title, body: changed.body, quiet: true, platform: "Platform 7", delay: null });
  const late = attentionUpdate(state({}), state({ statusLabel: "Delayed", statusDetail: "+6m", arrivalDate: 17560 }), payload, {}, 9000).alert!;
  assert.equal(classifyAlert(late, payload).kind, "delay");
  assert.equal(classifyAlert(late, payload).delay, 6);
  const welcome = attentionUpdate(state({}), state({ statusLabel: "Arrived", lastPassedIndex: 2 }), payload, {}, 17300).alert!;
  assert.equal(classifyAlert(welcome, payload).kind, "arrived");
  assert.equal(classifyAlert(welcome, payload).quiet, true);
  assert.equal(classifyAlert({ title: "Approaching Aldershot", body: "" }, payload).kind, "stop");
  assert.equal(classifyAlert({ title: "Approaching NI", body: "" }, payload).kind, "approaching");
});

test("ticks without alert data skip notification rules (old saved runs grade as before)", () => {
  const trip = plan(["UN", "BL", "MD", "WE"], 0);
  const result = evaluateTrip(trip, [
    tick(-5, { status: "Delayed", detail: "+8m", platform: "Platform 5" }),
    tick(-4, { status: "Delayed", detail: "+8m", platform: "Platform 7" }),
  ]);
  assert.equal(result.stats.alerts, null);
  assert.deepEqual(notifRules(result.findings), []);
  const summary = summarizeDay({ version: 1, day: "2026-11-12", createdAt: "", config: DEFAULT_QA_CONFIG, missing: [], trips: [trip] }, { [trip.id]: result }, new Set(), true);
  assert.deepEqual(summary.alerts, { trips: 0, total: 0, byKind: {} });
  assert.doesNotMatch(discordSummary(summary), /Notifications/);
});

test("platform alerts must match the card, follow every change promptly, and match GO's final platform", () => {
  const trip = plan(["UN", "BL", "MD", "WE"], 0);
  const atUnion = glance("UN", null, "BL", false);
  const good = evaluateTrip(trip, [
    tick(-10, { platform: "Platform 5", alerts: [], glance: atUnion }),
    tick(-9, { platform: "Platform 7", alerts: [platformAlert("Platform 7")], union: "7", glance: atUnion }),
  ]);
  assert.deepEqual(notifRules(good.findings), []);
  assert.deepEqual(good.stats.alerts, { platform: 1 });

  const mismatch = evaluateTrip(trip, [tick(-9, { platform: "Platform 7", alerts: [platformAlert("Platform 6")], glance: atUnion })]);
  assert.ok(notifRules(mismatch.findings).includes("alert-platform-mismatch:fail"));

  const missing = evaluateTrip(trip, [
    tick(-10, { platform: "Platform 5", alerts: [], glance: atUnion }),
    tick(-9, { platform: "Platform 7", alerts: [], glance: atUnion }),
    tick(-8, { platform: "Platform 7", alerts: [], glance: atUnion }),
  ]);
  assert.match(missing.findings.find(f => f.rule === "missing-platform-alert")!.message, /"Platform 5" → "Platform 7"/);

  const late = evaluateTrip(trip, [
    tick(-12, { platform: "Platform 5", alerts: [], glance: atUnion }),
    ...[-11, -10, -9, -8].map(m => tick(m, { platform: "Platform 7", alerts: [], glance: atUnion })),
    tick(-7, { platform: "Platform 7", alerts: [platformAlert("Platform 7")], glance: atUnion }),
  ]);
  assert.equal(late.findings.find(f => f.rule === "alert-late")?.severity, "warn");

  const wrong = evaluateTrip(trip, [
    tick(-9, { platform: "Platform 7", alerts: [platformAlert("Platform 7")], glance: atUnion }),
    tick(-2, { platform: "Platform 7", union: "9", alerts: [], glance: atUnion }),
  ]);
  assert.ok(notifRules(wrong.findings).includes("alert-platform-wrong:fail"));

  const noop = evaluateTrip(trip, [
    tick(-10, { platform: "Platform 5 · Scheduled", alerts: [], glance: atUnion }),
    tick(-9, { platform: "Platform 5", alerts: [platformAlert("Platform 5")], glance: atUnion }),
  ]);
  assert.ok(notifRules(noop.findings).includes("alert-platform-noop:warn"));
});

test("delay alerts must match a Delayed card; a 5+ min delay without an alert fails, a slow one warns", () => {
  const trip = plan(["UN", "BL", "MD", "WE"], 0);
  const mismatch = evaluateTrip(trip, [tick(-5, { status: "On Time", alerts: [delayAlert(6)] })]);
  assert.ok(notifRules(mismatch.findings).includes("alert-delay-mismatch:fail"));

  const missing = evaluateTrip(trip, [-6, -5, -4].map(m => tick(m, { status: "Delayed", detail: "+7m", alerts: [] })));
  assert.ok(rules(missing.findings).includes("missing-delay-alert:fail"));

  const slow = evaluateTrip(trip, [
    ...[-10, -9, -8, -7, -6].map(m => tick(m, { status: "Delayed", detail: "+7m", alerts: [] })),
    tick(-5, { status: "Delayed", detail: "+7m", alerts: [delayAlert(7)] }),
  ]);
  assert.equal(slow.findings.find(f => f.rule === "alert-late")?.severity, "warn");
  assert.ok(!rules(slow.findings).includes("missing-delay-alert:fail"));

  const prompt = evaluateTrip(trip, [
    tick(-6, { status: "Delayed", detail: "+3m", alerts: [delayAlert(3)] }),
    tick(-5, { status: "Delayed", detail: "+7m", alerts: [delayAlert(7)] }),
  ]);
  assert.deepEqual(notifRules(prompt.findings), []);

  const flip = evaluateTrip(trip, [
    tick(-9, { status: "Delayed", detail: "+4m", alerts: [delayAlert(4)] }),
    tick(-8, { status: "Delayed", detail: "+8m", alerts: [delayAlert(8)] }),
    tick(-7, { status: "Delayed", detail: "+4m", alerts: [delayAlert(4)] }),
  ]);
  assert.ok(notifRules(flip.findings).includes("alert-flip-flop:warn"));
  assert.ok(notifRules(flip.findings).includes("duplicate-alert:warn"));
});

test("a cancelled card needs a notification saying so; a matching service alert counts", () => {
  const trip = plan(["UN", "BL", "MD", "WE"], 0);
  const cancelled = [tick(-10, { status: "Cancelled", alerts: [] }), tick(-9, { status: "Cancelled", alerts: [] })];
  assert.ok(rules(evaluateTrip(trip, cancelled).findings).includes("missing-cancel-alert:fail"));
  const dep = clock(T0).replace(/^0?(\d+):/, (_, h) => `${Number(h) % 12 || 12}:`);
  const otherTrip = alert("service-alert", "Kitchener line", { body: "The 23:59 Union to Bloor trip is cancelled." });
  assert.ok(rules(evaluateTrip(trip, [...cancelled, tick(-8, { status: "Cancelled", alerts: [otherTrip] })]).findings).includes("missing-cancel-alert:fail"));
  const thisTrip = alert("service-alert", "Kitchener line", { body: `The ${dep} Union to Weston trip is cancelled.` });
  assert.ok(!rules(evaluateTrip(trip, [...cancelled, tick(-8, { status: "Cancelled", alerts: [thisTrip] })]).findings).includes("missing-cancel-alert:fail"));
});

test("no trip alert after arrival, and Welcome only once GO has the train at the destination", () => {
  const trip = plan(["UN", "BL", "MD", "WE"], 0);
  const welcome = alert("arrived", "Welcome to WE!", { quiet: true });
  const early = evaluateTrip(trip, [
    tick(30, { phase: "onboard", last: 1, nextStop: "MD", alerts: [welcome], glance: glance(null, "BL", "MD") }),
    tick(31, { phase: "onboard", last: 1, nextStop: "MD", alerts: [alert("stop", "Approaching MD")], glance: glance(null, "BL", "MD") }),
  ]);
  assert.ok(notifRules(early.findings).includes("alert-arrived-early:fail"));
  assert.ok(notifRules(early.findings).includes("alert-after-arrival:fail"));

  const fine = evaluateTrip(trip, [
    tick(38, { phase: "onboard", last: 2, nextStop: "WE", alerts: [alert("approaching", "Approaching WE")], glance: glance(null, "MD", "WE") }),
    tick(40, { phase: "arrived", last: 3, status: "Arrived", alerts: [welcome], glance: glance("WE", "MD", null, false) }),
    tick(43, { phase: "arrived", last: 3, status: "Arrived", alerts: [alert("service-alert", "Line notice")], glance: glance("WE", "MD", null, false) }),
  ]);
  assert.deepEqual(notifRules(fine.findings), []);
  const summary = summarizeDay({ version: 1, day: "2026-11-12", createdAt: "", config: DEFAULT_QA_CONFIG, missing: [], trips: [trip] }, { [trip.id]: fine }, new Set(), true);
  assert.deepEqual(summary.alerts, { trips: 1, total: 3, byKind: { approaching: 1, arrived: 1, "service-alert": 1 } });
  assert.match(discordSummary(summary), /Notifications on 1 trip\(s\): 3 would have sent \(approaching 1, arrived 1, service-alert 1\)/);
});

test("shadow ticks record attention alerts and favourite service alerts posted after tracking starts", async () => {
  const store = new MemoryStore();
  await store.set(qaKeys.summary("2026-11-12"), { day: "2026-11-12" });
  const tripStops = [["UN", "08:30"], ["EX", "08:35"], ["AL", "09:15"]] as const;
  const trackSchedule = { Lines: { Line: [{ Code: "LW", Direction: "W", Trip: [{ Number: "1005", Stops: tripStops.map(([Code, t]) => ({ Code, Time: day13(t) })) }] }] } };
  let platform = "5";
  const message = (Code: string, subject: string) => ({ Code, SubjectEnglish: subject, BodyEnglish: `${subject} body`, Lines: [{ Code: "LW" }], Stops: [] });
  let posted = [message("A1", "Elevator out at Exhibition")];
  let alertFetches = 0;
  const feeds = {
    activeTrains: async () => ({ Trips: { Trip: [] } }),
    nextService: async (code: string) => ({ NextService: { StopCode: code, Lines: [{ StopCode: code, TripNumber: "1005", LineCode: "LW", ScheduledDepartureTime: day13("08:30"), ComputedDepartureTime: day13("08:30"), ScheduledPlatform: platform, ActualPlatform: platform }] } }),
    unionDepartures: async () => ({ AllDepartures: { Trip: [{ TripNumber: "1005", Platform: platform }] } }),
    tripSchedule: async () => ({ Trips: [{ Stops: tripStops.map(([Code, t]) => ({ Code, DepartureTime: { Scheduled: day13(t) }, ArrivalTime: { Scheduled: day13(t) }, Track: { Scheduled: platform, Actual: platform } })) }] }),
  };
  const deps = {
    store, feeds, config: { ...DEFAULT_QA_CONFIG, busRoutes: [], window: { start: null, end: 570 } },
    fetchAllLines: async () => ({ AllLines: { Line: [{ Code: "LW", Name: "Lakeshore West", IsTrain: true, Variant: [{ Direction: "W" }] }] } }),
    fetchLineSchedule: async () => trackSchedule,
    serviceAlerts: async () => { alertFetches += 1; return [{ Metadata: { ErrorCode: "200" }, Messages: { Message: posted } }, { Metadata: { ErrorCode: "204" } }]; },
  };
  const run = (iso: string) => { store.data.delete("qa:v1:cadence"); return runShadowQATick(deps, new Date(iso)); };
  await run("2026-11-13T07:05:00Z");
  await run("2026-11-13T13:05:00Z");
  platform = "7";
  posted = [...posted, message("A2", "Lakeshore West delays")];
  await run("2026-11-13T13:06:00Z");
  const ticks = await store.lrange<QATick>(qaKeys.ticks("2026-11-13", "T1005"), 0, -1);
  assert.equal(ticks.length, 2);
  assert.deepEqual(ticks[0].alerts, [], "alerts already posted when tracking starts are the baseline");
  const kinds = ticks[1].alerts!.map(a => a.kind);
  assert.ok(kinds.includes("service-alert"), `got ${kinds}`);
  assert.equal(ticks[1].alerts!.find(a => a.kind === "service-alert")?.title, "Lakeshore West delays");
  const platformChange = ticks[1].alerts!.find(a => a.kind === "platform");
  assert.ok(platformChange, `platform change alert expected, card showed ${ticks[0].platform} → ${ticks[1].platform}`);
  assert.deepEqual(platformTokens(platformChange.platform), ["7"]);
  assert.equal(alertFetches, 2, "one alert feed fetch per QA tick");
  const state = (await store.hgetall<Record<string, { attention?: { platform?: string }; serviceSeen?: string[] }>>(qaKeys.state("2026-11-13")))!.T1005;
  assert.deepEqual(platformTokens(state.attention?.platform), ["7"]);
  assert.equal(state.serviceSeen?.length, 2);
});

test("the Trip cancelled alert satisfies the cancel rule, and must match a cancelled card", () => {
  const trip = plan(["UN", "BL", "MD", "WE"], 0);
  const cancelAlert = alert("cancelled", "Trip cancelled", { body: "GO has cancelled the 5:00 PM Kitchener train from UN to WE. Check the next departure." });
  assert.equal(classifyAlert({ title: "Trip cancelled", body: "" }, trip.payload).kind, "cancelled");
  const prompt = evaluateTrip(trip, [tick(-10, { status: "Cancelled", alerts: [cancelAlert] }), tick(-9, { status: "Cancelled", alerts: [] })]);
  assert.deepEqual(rules(prompt.findings).filter(r => /cancel|alert/.test(r)), []);

  const slow = evaluateTrip(trip, [
    ...[-12, -11, -10, -9].map(m => tick(m, { status: "Cancelled", alerts: [] })),
    tick(-8, { status: "Cancelled", alerts: [cancelAlert] }),
  ]);
  assert.equal(slow.findings.find(f => f.rule === "alert-late")?.severity, "warn");
  assert.ok(!rules(slow.findings).includes("missing-cancel-alert:fail"));

  const wrongCard = evaluateTrip(trip, [tick(-10, { status: "On Time", alerts: [cancelAlert] })]);
  assert.ok(rules(wrongCard.findings).includes("alert-cancel-mismatch:fail"));

  const warnedFirst = evaluateTrip(trip, [
    tick(-20, { status: "Live tracking unavailable", alerts: [alert("unverified", "Can't confirm your train")] }),
    tick(-10, { status: "Cancelled", alerts: [] }),
  ]);
  assert.ok(!rules(warnedFirst.findings).includes("missing-cancel-alert:fail"), "policy suppresses the cancel alert after Can't confirm");
});

const miltonEast = ["ML", "LS", "ME", "SR", "ER", "CO", "DI", "KP", "UN"];

test("2726: a track-point glance (H403 → ER) counts as past the boarding stop", () => {
  assert.equal(glancePosition(miltonEast, { at: "H403", prev: "H403", next: "ER", moving: true, delay: 67 }), 3.5);
  const trip = plan(miltonEast, 3, { id: "T2726", lineCode: "MI", tripNumber: "2726" });
  const ticks = [
    tick(3, { glance: glance(null, "ME", "SR") }),
    tick(4, { phase: "onboard", last: 3, nextStop: "ER", glance: glance(null, "ME", "SR") }),
    tick(5, { phase: "onboard", last: 3, nextStop: "ER", glance: glance("H403", "H403", "ER") }),
    tick(6, { phase: "onboard", last: 3, nextStop: "ER", glance: glance("ER", "ER", "MISS", false) }),
  ];
  const result = evaluateTrip(trip, ticks);
  assert.equal(result.stats.trainLeftAt, T0 + 5 * 60);
  assert.match(result.findings.find(f => f.rule === "departed-early")!.message, /1 min later/);
});

test("alerts listing more than 9 stops are logged once", async () => {
  const { logWideStopAlerts } = await import("../lib/qa-runner.js");
  const lines: string[] = [];
  const original = console.info;
  console.info = (...args: unknown[]) => { lines.push(args.join(" ")); };
  try {
    const wide = { id: "WIDE-1", fingerprint: "f-wide", title: "Delays", body: "", lineCodes: ["LE"], stationCodes: Array.from({ length: 12 }, (_, i) => `S${i}`) };
    logWideStopAlerts([wide]);
    logWideStopAlerts([wide]);
  } finally {
    console.info = original;
  }
  assert.equal(lines.length, 1);
  assert.match(lines[0], /12 stops/);
});
