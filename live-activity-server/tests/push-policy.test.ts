import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { decidePush } from "../lib/push-policy.js";
import type { ContentState, RegisterSessionBody } from "../lib/types.js";

const fixture: RegisterSessionBody = JSON.parse(readFileSync(new URL("../fixtures/register-smoke.json", import.meta.url), "utf8"));
const swiftEpochOffset = 978_307_200;
const nowMs = Date.UTC(2026, 9, 18, 21, 0, 0);

function stateDepartingIn(minutes: number, overrides: Partial<ContentState> = {}): ContentState {
  const departureDate = nowMs / 1000 - swiftEpochOffset + minutes * 60;
  return {
    ...fixture.contentState,
    departureDate,
    arrivalDate: departureDate + 3600,
    statusLabel: "Delayed",
    statusDetail: "+3m",
    ...overrides,
  };
}

test("a one-minute delay drift far from departure is low priority", () => {
  const previous = stateDepartingIn(40);
  const next = { ...previous, statusDetail: "+4m", departureDate: previous.departureDate + 60, arrivalDate: previous.arrivalDate + 60 };
  assert.deepEqual(decidePush(previous, next, nowMs), { shouldPush: true, priority: 5, reason: "minor-change" });
});

test("a two-minute delay jump is high priority", () => {
  const previous = stateDepartingIn(40);
  const next = { ...previous, statusDetail: "+5m", departureDate: previous.departureDate + 120 };
  assert.equal(decidePush(previous, next, nowMs).priority, 10);
});

test("near boarding, a one-minute departure shift is high priority", () => {
  const previous = stateDepartingIn(8);
  const next = { ...previous, statusDetail: "+4m", departureDate: previous.departureDate + 60 };
  assert.equal(decidePush(previous, next, nowMs).priority, 10);
});

test("staying Delayed does not make unrelated changes high priority", () => {
  const previous = stateDepartingIn(40, { trainDistanceToOriginKm: 20 });
  const next = { ...previous, trainDistanceToOriginKm: 18 };
  assert.equal(decidePush(previous, next, nowMs).priority, 5);
});

test("going from on time to delayed, and platform changes, stay high priority", () => {
  const onTime = stateDepartingIn(40, { statusLabel: "On time", statusDetail: null });
  assert.equal(decidePush(onTime, { ...onTime, statusLabel: "Delayed", statusDetail: "+1m" }, nowMs).priority, 10);
  assert.equal(decidePush(onTime, { ...onTime, fromPlatformText: "12" }, nowMs).priority, 10);
});
