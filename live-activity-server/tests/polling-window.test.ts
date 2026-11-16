import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { runPollCycle } from "../lib/poll-runner.js";
import { sessionPollingHasStarted } from "../lib/push-policy.js";
import type { LiveActivitySession, RegisterSessionBody, TripSnapshot } from "../lib/types.js";

const fixture: RegisterSessionBody = JSON.parse(readFileSync(new URL("../fixtures/register-smoke.json", import.meta.url), "utf8"));
const swiftEpochOffset = 978_307_200;

function savedTrip(minutesUntilDeparture: number, nowMs: number): LiveActivitySession {
  const departureDate = nowMs / 1000 - swiftEpochOffset + minutesUntilDeparture * 60;
  const arrivalDate = departureDate + 3600;
  const contentState = { ...fixture.contentState, departureDate, arrivalDate };
  return {
    ...fixture, payload: { ...fixture.payload, departureDate, arrivalDate }, contentState,
    lastContentState: contentState, createdAt: nowMs, updatedAt: nowMs, lastPushedAt: null,
  };
}

function pollHarness(sessions: LiveActivitySession[]) {
  const calls = { refresh: 0, push: 0, update: 0, delete: 0 };
  const dependencies = {
    listActiveSessions: async () => sessions,
    runFavouriteAlertPoll: async () => ({ subscriptions: 0, pushed: 0, errors: 0 }),
    runScheduledStarts: async () => ({ due: 0, started: 0, dropped: 0, errors: 0 }),
    refreshTripSnapshot: async (payload: LiveActivitySession["payload"]): Promise<TripSnapshot> => {
      calls.refresh += 1;
      return { ...fixture.contentState, departureDate: payload.departureDate, arrivalDate: payload.arrivalDate,
        prevStopCode: null, nextStopCode: "ET", hasLiveUpdate: true };
    },
    sendLiveActivityUpdate: async () => { calls.push += 1; },
    updateSessionAfterPush: async () => { calls.update += 1; },
    deleteSession: async () => { calls.delete += 1; },
  };
  return { calls, dependencies };
}

test("a trip saved two hours early performs no live fetch, push or session write", async () => {
  const now = Date.now();
  const session = savedTrip(120, now);
  // Existing deployments may already have sent an early update; still defer them.
  session.lastPushedAt = now - 120_000;
  const { calls, dependencies } = pollHarness([session]);
  const result = await runPollCycle(dependencies, now);
  assert.equal(result.sessions, 0, "no active cadence / aggressive follow-ups for future-only trips");
  assert.equal(result.deferred, 1);
  assert.deepEqual(calls, { refresh: 0, push: 0, update: 0, delete: 0 });
});

test("polling begins at exactly departure minus 30 minutes, never before", () => {
  const now = Date.now();
  const session = savedTrip(30, now);
  assert.equal(sessionPollingHasStarted(session, now - 1), false);
  assert.equal(sessionPollingHasStarted(session, now), true);
});

test("the same queued session starts on a later scheduler tick without app registration", async () => {
  const now = Date.now();
  const session = savedTrip(120, now);
  const { calls, dependencies } = pollHarness([session]);
  await runPollCycle(dependencies, now);
  assert.equal(calls.refresh, 0);
  const result = await runPollCycle(dependencies, now + 90 * 60_000);
  assert.equal(result.sessions, 1);
  assert.equal(result.deferred, 0);
  assert.equal(result.errors, 0);
  assert.deepEqual(calls, { refresh: 1, push: 1, update: 1, delete: 0 });
});

test("inside-window saves start immediately while early saves stay deferred", async () => {
  const now = Date.now();
  const early = savedTrip(120, now);
  const due = { ...savedTrip(15, now), sessionID: "due-session" };
  const { calls, dependencies } = pollHarness([early, due]);
  const result = await runPollCycle(dependencies, now);
  assert.equal(result.sessions, 1);
  assert.equal(result.deferred, 1);
  assert.equal(result.errors, 0);
  assert.equal(calls.refresh, 1);
  assert.equal(calls.push, 1);
});

/** Trip 15570 (Nov 10): tracked at 11:06 for 12:51, the card still read "Leaves in 1h 44 min" at 12:00. */
test("a bus trip saved two hours early is kept fresh so its countdown redraws", async () => {
  const now = Date.now();
  const session = savedTrip(105, now);
  session.payload = { ...session.payload, mode: "bus", stopCodes: ["02617", "02616", "00180"] };
  session.lastPushedAt = now - 61_000;
  const { calls, dependencies } = pollHarness([session]);
  const result = await runPollCycle(dependencies, now);
  assert.equal(result.deferred, 0);
  assert.equal(calls.push, 1);
});

test("a later delay does not put an already-due trip back to sleep", () => {
  const now = Date.now();
  const session = savedTrip(-5, now);
  session.lastContentState.departureDate += 3 * 3600;
  assert.equal(sessionPollingHasStarted(session, now), true);
});

test("an earlier known departure opens the polling window earlier", () => {
  const now = Date.now();
  const session = savedTrip(45, now);
  session.lastContentState.departureDate -= 20 * 60;
  assert.equal(sessionPollingHasStarted(session, now), true);
});

test("server pushes are stamped with when their live data was fetched", async () => {
  const now = Date.now();
  const session = savedTrip(5, now);
  const { dependencies } = pollHarness([session]);
  let pushedObservedAt: number | null | undefined;
  dependencies.sendLiveActivityUpdate = async (params: { contentState: { observedAt?: number | null } }) => {
    pushedObservedAt = params.contentState.observedAt;
  };
  const before = Date.now() / 1000 - swiftEpochOffset;
  await runPollCycle(dependencies, now);
  const after = Date.now() / 1000 - swiftEpochOffset;
  assert.ok(typeof pushedObservedAt === "number", "push should include observedAt");
  assert.ok(pushedObservedAt >= before - 1 && pushedObservedAt <= after + 1);
});

/** Seeds lastContentState with what the server would push now, so the next tick is a no-op. */
async function settledSession(minutesUntilDeparture: number, now: number, lastPushedAgoMs: number) {
  const session = savedTrip(minutesUntilDeparture, now);
  const { dependencies } = pollHarness([session]);
  dependencies.updateSessionAfterPush = async (
    _id: string,
    state: LiveActivitySession["lastContentState"],
    history: LiveActivitySession["attentionHistory"]
  ) => {
    session.lastContentState = state;
    session.attentionHistory = history;
  };
  await runPollCycle(dependencies, now);
  session.lastPushedAt = Date.now() - lastPushedAgoMs;
  return session;
}

function capturePushes(session: LiveActivitySession) {
  const { dependencies } = pollHarness([session]);
  const pushes: Array<{ priority: number; staleWindowSeconds?: number }> = [];
  dependencies.sendLiveActivityUpdate = async (params: { priority: number; staleWindowSeconds?: number }) => {
    pushes.push(params);
  };
  return { dependencies, pushes };
}

/** Trip 1638 (Nov 15): seven p5 keep-alives accepted by APNs, none shown on the locked phone. */
test("before boarding, unchanged trips get a priority-10 keep-alive every 4 minutes", async () => {
  const now = Date.now();
  const quiet = await settledSession(25, now, 61_000);
  const early = capturePushes(quiet);
  await runPollCycle(early.dependencies, now);
  assert.equal(early.pushes.length, 0, "no keep-alive one minute after the last push");

  quiet.lastPushedAt = Date.now() - 241_000;
  const due = capturePushes(quiet);
  await runPollCycle(due.dependencies, now);
  assert.equal(due.pushes.length, 1);
  assert.equal(due.pushes[0].priority, 10);
  assert.equal(due.pushes[0].staleWindowSeconds, 360, "stale window outlasts one late keep-alive");
});

test("in the boarding window keep-alives go every minute at priority 10", async () => {
  const now = Date.now();
  const boarding = await settledSession(5, now, 61_000);
  const { dependencies, pushes } = capturePushes(boarding);
  await runPollCycle(dependencies, now);
  assert.equal(pushes.length, 1);
  assert.equal(pushes[0].priority, 10);
  assert.equal(pushes[0].staleWindowSeconds, 120);
});

test("a schedule-fallback push stays fresh; a lost position with no fallback goes stale", async () => {
  const now = Date.now();
  for (const [scheduleFallback, expected] of [[true, true], [false, false]] as const) {
    const session = savedTrip(-3, now);
    const { dependencies } = pollHarness([session]);
    const refresh = dependencies.refreshTripSnapshot;
    dependencies.refreshTripSnapshot = async (payload: LiveActivitySession["payload"]) => ({
      ...(await refresh(payload)), hasLiveUpdate: false, scheduleFallback,
    });
    let pushedLive: boolean | undefined;
    dependencies.sendLiveActivityUpdate = async (params: { hasLiveUpdate?: boolean }) => {
      pushedLive = params.hasLiveUpdate;
    };
    await runPollCycle(dependencies, now);
    assert.equal(pushedLive, expected);
  }
});
