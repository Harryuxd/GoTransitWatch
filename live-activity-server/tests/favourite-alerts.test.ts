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

test("timestamp/status-only refreshes cannot replay the same alert, but text edits can", async () => {
  const history: string[] = [];
  let sends = 0;
  const dependencies = { delivered: async () => history,
    send: async () => { sends++; }, record: async (_: string, fingerprints: string[]) => { history.push(...fingerprints); } };
  await deliverSubscriptionAlerts(subscription, alerts, dependencies);
  for (let minute = 13; minute < 20; minute++) {
    const refreshed = structuredClone(feed);
    refreshed.Messages.Message[0].PostedDateTime = `2026-10-17 00:${minute}:00`;
    refreshed.Messages.Message[0].Status = "UPD";
    assert.equal(await deliverSubscriptionAlerts(subscription, parseFavouriteAlerts(refreshed), dependencies), 0);
  }
  assert.equal(sends, 1);
  const updated = structuredClone(feed);
  updated.Messages.Message[0].AlertDescription = "All trains are now cancelled.";
  assert.equal(await deliverSubscriptionAlerts(subscription, parseFavouriteAlerts(updated), dependencies), 1);
  assert.equal(sends, 2);
});

test("existing delivery history migrates silently to the text fingerprint", async () => {
  const delivered = [alerts[0].legacyFingerprint!];
  let sends = 0;
  await deliverSubscriptionAlerts(subscription, alerts, {
    delivered: async () => delivered, send: async () => { sends++; },
    record: async (_id, fingerprints) => { delivered.push(...fingerprints); },
  });
  assert.equal(sends, 0);
  assert.ok(delivered.includes(alerts[0].fingerprint));
  const refreshed = structuredClone(feed);
  refreshed.Messages.Message[0].PostedDateTime = "2026-10-17 00:59:59";
  assert.equal(matchingNewAlerts(subscription, parseFavouriteAlerts(refreshed), delivered).length, 0);
});

test("reinstalled apps sharing an APNs token use only the latest subscription preferences", async () => {
  const { groupAlertSubscriptions } = await import("../lib/favourite-alert-poller.js");
  const newer = { ...subscription, installationID: "00000000-0000-0000-0000-000000000002", updatedAt: 2000, lineCodes: ["LW"] };
  const groups = groupAlertSubscriptions([{ ...subscription, updatedAt: 1000 }, newer]);
  assert.equal(groups.length, 1);
  assert.equal(groups[0][0].installationID, newer.installationID);
  assert.deepEqual(groups[0][0].lineCodes, ["LW"]);
  assert.equal(groupAlertSubscriptions([subscription, { ...newer, environment: "production" }]).length, 2);
});

// buses-in-onboarding: followed GO bus routes get alerts like lines and stations (2026-11-29 feed shapes).
const busFeed = { Messages: { Message: [
  { Code: "BUS19", SubjectEnglish: "Bus delay – Route 19", BodyEnglish: "Buses are delayed 25 minutes.", Lines: [{ Code: "19" }] },
  { Code: "BUS40", SubjectEnglish: "Bus delay – Route 40", BodyEnglish: "Buses are delayed.", Lines: [{ Code: "040" }] },
] } };
const busAlerts = parseFavouriteAlerts(busFeed);
const busRider: AlertSubscription = { ...subscription, lineCodes: [], stationCodes: [], busRouteCodes: ["19"] };
test("a followed bus route gets its alert once; other routes don't", () => {
  assert.deepEqual(matchingNewAlerts(busRider, busAlerts, []).map(a => a.id), ["BUS19"]);
  assert.equal(matchingNewAlerts(busRider, busAlerts, [busAlerts[0].fingerprint]).length, 0, "already delivered");
});
test("route numbers match without leading zeros or case differences", () => {
  assert.deepEqual(matchingNewAlerts({ ...busRider, busRouteCodes: ["40"] }, busAlerts, []).map(a => a.id), ["BUS40"]);
  const lettered = parseFavouriteAlerts({ Messages: { Message: [{ Code: "B16", SubjectEnglish: "Detour", Lines: [{ Code: "16a" }] }] } });
  assert.equal(matchingNewAlerts({ ...busRider, busRouteCodes: ["016A"] }, lettered, []).length, 1);
});
test("subscriptions accept bus routes and older apps without the field", () => {
  const base = { installationID: subscription.installationID, pushToken: "a".repeat(64), environment: "production", enabled: true,
    lineCodes: [], stationCodes: [], deliveredFingerprints: [], revision: 2 };
  assert.deepEqual(validateSubscription({ ...base, busRouteCodes: ["019", "40", "40"] }).busRouteCodes, ["19", "40"]);
  assert.equal(validateSubscription(base).busRouteCodes, undefined, "older apps omit it");
  assert.throws(() => validateSubscription({ ...base, busRouteCodes: [7] }), /busRouteCodes/);
  assert.equal(matchingNewAlerts({ ...validateSubscription(base), lineCodes: ["KI"] }, alerts, []).length, 1, "lines still work");
});
