import assert from "node:assert/strict";
import { test } from "node:test";
import { pollSignature } from "../lib/favourite-alert-poller.js";
import type { AlertSubscription, FavouriteAlert } from "../lib/favourite-alerts.js";

const alert = (fingerprint: string) => ({ id: fingerprint, fingerprint, title: "t", body: "b", lineCodes: [], stationCodes: [] }) as unknown as FavouriteAlert;
const sub = (id: string, revision = 1, extra: Partial<AlertSubscription> = {}) => ({
  installationID: id, pushToken: "aa", environment: "production", enabled: true, lineCodes: ["KI"],
  stationCodes: [], deliveredFingerprints: [], revision, updatedAt: 1000, ...extra,
}) as AlertSubscription;

test("the skip signature ignores order and changes with any alert or subscription edit", () => {
  const base = pollSignature([alert("a"), alert("b")], [sub("1"), sub("2")]);
  assert.equal(pollSignature([alert("b"), alert("a")], [sub("2"), sub("1")]), base, "order doesn't matter");
  assert.notEqual(pollSignature([alert("a"), alert("b"), alert("c")], [sub("1"), sub("2")]), base, "new alert");
  assert.notEqual(pollSignature([alert("a")], [sub("1"), sub("2")]), base, "alert ended");
  assert.notEqual(pollSignature([alert("a"), alert("b")], [sub("1", 2), sub("2")]), base, "subscription resaved");
  assert.notEqual(pollSignature([alert("a"), alert("b")], [sub("1"), sub("2"), sub("3")]), base, "new rider");
  assert.notEqual(pollSignature([alert("a"), alert("b")], [sub("1", 1, { pushToken: "bb" }), sub("2")]), base, "new token");
});

test("rejected push tokens are remembered by digest, ignoring case and spaces", async () => {
  const { pushTokenDigest } = await import("../lib/alert-subscription-store.js");
  assert.equal(pushTokenDigest("ABCD"), pushTokenDigest(" abcd "));
  assert.notEqual(pushTokenDigest("abcd"), pushTokenDigest("abce"));
});

test("Live Activity stats use Toronto days and never store the raw token", async () => {
  const { statsDay, deviceKey } = await import("../lib/live-activity-stats.js");
  assert.equal(statsDay(new Date("2026-11-30T03:00:00Z")), "2026-11-29", "10 pm in Toronto is still Sunday");
  const key = deviceKey({ alertPushToken: "ABCDEF", pushToken: "zz" });
  assert.equal(key, deviceKey({ alertPushToken: "abcdef", pushToken: "yy" }));
  assert.ok(!key.includes("abcdef"));
  assert.notEqual(deviceKey({ alertPushToken: null, pushToken: "zz" }), key);
});
