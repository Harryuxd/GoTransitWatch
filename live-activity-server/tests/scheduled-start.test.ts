import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { runScheduledStarts, scheduledStartAlert } from "../lib/scheduled-start-runner.js";
import type { RegisterSessionBody, ScheduledStart, TripSnapshot } from "../lib/types.js";

const fixture: RegisterSessionBody = JSON.parse(readFileSync(new URL("../fixtures/register-smoke.json", import.meta.url), "utf8"));
const swiftEpochOffset = 978_307_200;
const nowMs = Date.UTC(2026, 9, 21, 12, 0, 0);

function scheduled(minutesUntilDeparture: number, attempts = 0): ScheduledStart {
  const departureDate = nowMs / 1000 - swiftEpochOffset + minutesUntilDeparture * 60;
  const arrivalDate = departureDate + 3600;
  return {
    sessionID: `track-${minutesUntilDeparture}`,
    pushToStartToken: "abc123",
    environment: "sandbox",
    startAt: Math.floor(nowMs / 1000) - 30,
    payload: { ...fixture.payload, departureDate, arrivalDate },
    attributes: { sessionID: `track-${minutesUntilDeparture}`, kind: "tracking" },
    contentState: { ...fixture.contentState, departureDate, arrivalDate },
    createdAt: nowMs,
    attempts,
  };
}

function harness(records: ScheduledStart[], sendError?: Error) {
  const calls = { sent: [] as string[], deleted: [] as string[], attempts: [] as string[] };
  const deps = {
    listDueScheduledStarts: async () => records,
    deleteScheduledStart: async (id: string) => { calls.deleted.push(id); },
    recordScheduledStartAttempt: async (record: ScheduledStart) => { calls.attempts.push(record.sessionID); },
    refreshTripSnapshot: async (payload: ScheduledStart["payload"]): Promise<TripSnapshot> => ({
      ...fixture.contentState, departureDate: payload.departureDate, arrivalDate: payload.arrivalDate, hasLiveUpdate: true,
    }),
    sendLiveActivityStart: async (params: { pushToStartToken: string }) => {
      if (sendError) throw sendError;
      calls.sent.push(params.pushToStartToken);
    },
  };
  return { calls, deps };
}

test("a due trip is started once and its schedule removed", async () => {
  const { calls, deps } = harness([scheduled(180)]);
  const result = await runScheduledStarts(deps, nowMs);
  assert.deepEqual(result, { due: 1, started: 1, dropped: 0, errors: 0 });
  assert.deepEqual(calls.sent, ["abc123"]);
  assert.deepEqual(calls.deleted, ["track-180"]);
});

test("a trip that already arrived is dropped without a push", async () => {
  const { calls, deps } = harness([scheduled(-120)]);
  const result = await runScheduledStarts(deps, nowMs);
  assert.equal(result.dropped, 1);
  assert.equal(calls.sent.length, 0);
});

test("an expired push-to-start token drops the schedule", async () => {
  const { calls, deps } = harness([scheduled(180)], new Error("APNs start failed HTTP 410: Unregistered"));
  const result = await runScheduledStarts(deps, nowMs);
  assert.equal(result.dropped, 1);
  assert.deepEqual(calls.deleted, ["track-180"]);
});

test("a transient APNs failure is retried next cycle, then given up", async () => {
  const transient = new Error("APNs HTTP/2 request timed out");
  const first = harness([scheduled(180)], transient);
  assert.equal((await runScheduledStarts(first.deps, nowMs)).errors, 1);
  assert.deepEqual(first.calls.attempts, ["track-180"]);
  assert.equal(first.calls.deleted.length, 0);

  const exhausted = harness([scheduled(180, 5)], transient);
  assert.equal((await runScheduledStarts(exhausted.deps, nowMs)).dropped, 1);
});

test("the start alert names the line and corridor", () => {
  const alert = scheduledStartAlert(scheduled(180));
  assert.ok(alert.title.includes(fixture.payload.lineName));
  assert.ok(alert.body.includes(fixture.payload.fromName));
});
