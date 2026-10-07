import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { parseFavouriteAlerts, matchingNewAlerts, validateSubscription, type AlertSubscription } from "../lib/favourite-alerts.js";
import { deliverSubscriptionAlerts } from "../lib/favourite-alert-poller.js";
import { APNsAlertError } from "../lib/apns.js";
const feed = JSON.parse(readFileSync(new URL("../../Go Transit-TrackerTests/TestFixtures/service_alerts_minimal.json", import.meta.url), "utf8"));
const subscription: AlertSubscription = {
  installationID: "00000000-0000-0000-0000-000000000001", pushToken: "a".repeat(64),
  environment: "sandbox", lineCodes: ["KI"], stationCodes: [], enabled: true, deliveredFingerprints: [], revision: 1,
};
const alerts = parseFavouriteAlerts(feed);
test("matches opted-in lines without a tracked train; rejects unrelated lines and opt-outs", () => {
  assert.equal(matchingNewAlerts(subscription, alerts, []).length, 1);
  assert.equal(matchingNewAlerts({ ...subscription, lineCodes: ["LW"] }, alerts, []).length, 0);
  assert.equal(matchingNewAlerts({ ...subscription, enabled: false }, alerts, []).length, 0);
});
test("legacy GT and explicit station codes match", () => {
  const decoded = parseFavouriteAlerts({ Messages: { Message: [{ Code: "A", Lines: [{ Code: "GT" }], Stops: [{ Code: "UN" }] }] } });
  assert.equal(matchingNewAlerts(subscription, decoded, []).length, 1);
  assert.equal(matchingNewAlerts({ ...subscription, lineCodes: [], stationCodes: ["UN"] }, decoded, []).length, 1);
});
test("local migration and prior remote delivery prevent app-open replay; edits notify again", () => {
  assert.equal(matchingNewAlerts({ ...subscription, deliveredFingerprints: [alerts[0].fingerprint] }, alerts, []).length, 0);
  assert.equal(matchingNewAlerts(subscription, alerts, [alerts[0].fingerprint]).length, 0);
  const updated = structuredClone(feed);
  updated.Messages.Message[0].AlertDescription = "Now 20 minutes late.";
  assert.equal(matchingNewAlerts(subscription, parseFavouriteAlerts(updated), [alerts[0].fingerprint]).length, 1);
});
test("successful APNs acceptance records delivery and suppresses the next poll", async () => {
  const delivered: string[] = [];
  let sends = 0;
  const dependencies = {
    delivered: async () => delivered,
    send: async (push: Parameters<typeof import("../lib/apns.js").sendFavouriteAlertPush>[0]) => {
      sends += 1;
      assert.equal(push.title, "Kitchener delays");
      assert.deepEqual(push.alertIDs, ["ALERT-1"]);
      assert.equal(push.environment, "sandbox");
    },
    record: async (_: string, fingerprints: string[]) => { delivered.push(...fingerprints); },
  };
  assert.equal(await deliverSubscriptionAlerts(subscription, alerts, dependencies), 1);
  assert.equal(await deliverSubscriptionAlerts(subscription, alerts, dependencies), 0);
  assert.equal(sends, 1);
});
test("failed push remains eligible for retry", async () => {
  let records = 0;
  await assert.rejects(deliverSubscriptionAlerts(subscription, alerts, {
    delivered: async () => [], send: async () => { throw new Error("Transport unavailable"); },
    record: async () => { records += 1; },
  }));
  assert.equal(records, 0);
  assert.equal(matchingNewAlerts(subscription, alerts, []).length, 1);
});
test("invalid token cleanup does not remove devices on provider auth failures", () => {
  assert.equal(new APNsAlertError(410, "Unregistered").invalidDeviceToken, true);
  assert.equal(new APNsAlertError(400, "BadDeviceToken").invalidDeviceToken, true);
  assert.equal(new APNsAlertError(403, "ExpiredProviderToken").invalidDeviceToken, false);
});
test("subscription validation rejects invalid tokens, environments and revisions", () => {
  assert.deepEqual(validateSubscription(subscription), subscription);
  for (const changed of [{ environment: "invalid" }, { pushToken: "live activity token" }, { revision: -1 }, { stationCodes: "UN" }]) assert.throws(() => validateSubscription({ ...subscription, ...changed }));
  assert.equal(validateSubscription({ ...subscription, enabled: false, pushToken: "" }).enabled, false);
});
test("empty results are valid; failed or malformed snapshots cannot trigger replay", () => {
  assert.deepEqual(parseFavouriteAlerts({ Metadata: { ErrorCode: "204" } }), []);
  assert.throws(() => parseFavouriteAlerts({ Metadata: { ErrorCode: "500" } }));
  assert.throws(() => parseFavouriteAlerts({}));
});
