import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { runPollCycle } from "../lib/poll-runner.js";
import type { LiveActivitySession, RegisterSessionBody, TripSnapshot } from "../lib/types.js";

const fixture: RegisterSessionBody = JSON.parse(readFileSync(new URL("../fixtures/register-smoke.json", import.meta.url), "utf8"));
const swiftEpochOffset = 978_307_200;

/** A trip departing in 10 minutes, registered as `environment`. */
function session(environment: "sandbox" | "production", nowMs: number): LiveActivitySession {
  const departureDate = nowMs / 1000 - swiftEpochOffset + 10 * 60;
  const arrivalDate = departureDate + 45 * 60;
  const contentState = { ...fixture.contentState, departureDate, arrivalDate };
  return {
    ...fixture, environment, payload: { ...fixture.payload, departureDate, arrivalDate }, contentState,
    lastContentState: contentState, createdAt: nowMs, updatedAt: nowMs, lastPushedAt: null,
  };
}

/** APNs that only knows the token in `tokenEnvironment`, like a sandbox token sent to production. */
function harness(sessions: LiveActivitySession[], tokenEnvironment: "sandbox" | "production") {
  const sentTo: string[] = [];
  const savedEnvironments: (string | undefined)[] = [];
  const dependencies = {
    listActiveSessions: async () => sessions,
    runFavouriteAlertPoll: async () => ({ subscriptions: 0, pushed: 0, errors: 0 }),
    runScheduledStarts: async () => ({ due: 0, started: 0, dropped: 0, errors: 0 }),
    refreshTripSnapshot: async (payload: LiveActivitySession["payload"]): Promise<TripSnapshot> => ({
      ...fixture.contentState, departureDate: payload.departureDate, arrivalDate: payload.arrivalDate,
      prevStopCode: null, nextStopCode: "ET", hasLiveUpdate: true,
    }),
    sendLiveActivityUpdate: async (params: { environment: "sandbox" | "production" }) => {
      sentTo.push(params.environment);
      if (params.environment !== tokenEnvironment) {
        throw new Error('APNs update failed HTTP 400: {"reason":"BadDeviceToken"}');
      }
    },
    updateSessionAfterPush: async (
      _id: string, _state: unknown, _history?: unknown, environment?: "sandbox" | "production"
    ) => { savedEnvironments.push(environment); },
    deleteSession: async () => {},
  };
  return { sentTo, savedEnvironments, dependencies };
}

test("a sandbox token registered as production still gets its Live Activity update", async () => {
  const now = Date.now();
  const { sentTo, savedEnvironments, dependencies } = harness([session("production", now)], "sandbox");
  const result = await runPollCycle(dependencies, now);
  assert.equal(result.errors, 0);
  assert.equal(result.pushed, 1);
  assert.deepEqual(sentTo, ["production", "sandbox"]);
  assert.deepEqual(savedEnvironments, ["sandbox"], "later polls go straight to sandbox");
});

test("a production token registered as sandbox still gets its Live Activity update", async () => {
  const now = Date.now();
  const { sentTo, savedEnvironments, dependencies } = harness([session("sandbox", now)], "production");
  const result = await runPollCycle(dependencies, now);
  assert.equal(result.pushed, 1);
  assert.deepEqual(sentTo, ["sandbox", "production"]);
  assert.deepEqual(savedEnvironments, ["production"]);
});

test("a token that matches its environment is sent once and keeps its environment", async () => {
  const now = Date.now();
  const { sentTo, savedEnvironments, dependencies } = harness([session("production", now)], "production");
  const result = await runPollCycle(dependencies, now);
  assert.equal(result.pushed, 1);
  assert.deepEqual(sentTo, ["production"]);
  assert.deepEqual(savedEnvironments, [undefined]);
});

test("a token neither environment accepts counts as an error, not a push", async () => {
  const now = Date.now();
  const { sentTo, savedEnvironments, dependencies } = harness([session("production", now)], "none" as never);
  const result = await runPollCycle(dependencies, now);
  assert.equal(result.errors, 1);
  assert.equal(result.pushed, 0);
  assert.deepEqual(sentTo, ["production", "sandbox"]);
  assert.deepEqual(savedEnvironments, []);
});
