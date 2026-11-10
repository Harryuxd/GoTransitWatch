import { test } from "node:test";
import assert from "node:assert/strict";
import type { IncomingMessage, ServerResponse } from "node:http";
import { announcementAuthorized, announcementPayload, announcementRecipients, validateAnnouncement } from "../lib/announcements.js";
import type { AlertSubscription } from "../lib/favourite-alerts.js";
import { validateSubscription } from "../lib/favourite-alerts.js";
import handler from "../api/announcements/index.js";
import { deliverAnnouncementBatch, tokenHash } from "../lib/announcements.js";

const subscription: AlertSubscription = {
  installationID: "00000000-0000-0000-0000-000000000001", pushToken: "a".repeat(64),
  environment: "production", enabled: false, announcementsEnabled: true,
  lineCodes: [], stationCodes: [], deliveredFingerprints: [], revision: 1,
};
test("resuming a campaign never repeats accepted or uncertain sends and rechecks opt-outs", async () => {
  const states = new Map<string, string>();
  let sends = 0;
  let current = subscription;
  const deps = {
    claim: async (hash: string) => { if (states.has(hash)) return false; states.set(hash, "unknown"); return true; },
    record: async (hash: string, state: string) => { states.set(hash, state); },
    status: async (hash: string) => states.get(hash) ?? null,
    subscription: async () => current,
    send: async () => { sends++; },
    rejected: async () => false,
  };
  const campaign = { title: "Maintenance", body: "Details", environment: "production" as const,
    recipients: [{ id: subscription.installationID, tokenHash: tokenHash(subscription.pushToken) }], expiresAt: Date.now() + 60000 };
  assert.equal((await deliverAnnouncementBatch("one", campaign, 0, deps)).accepted, 1);
  await deliverAnnouncementBatch("one", campaign, 0, deps);
  assert.equal(sends, 1);
  states.clear();
  current = { ...subscription, announcementsEnabled: false };
  assert.equal((await deliverAnnouncementBatch("two", campaign, 0, deps)).skipped, 1);
  assert.equal(sends, 1);
  states.clear(); current = subscription;
  const uncertain = { ...deps, send: async () => { sends++; throw new Error("Socket timed out after write"); } };
  assert.equal((await deliverAnnouncementBatch("three", campaign, 0, uncertain)).unknown, 1);
  await deliverAnnouncementBatch("three", campaign, 0, uncertain);
  assert.equal(sends, 2);
});
test("announcement-only devices validate without following a line or enabling service alerts", () => {
  assert.deepEqual(validateSubscription(subscription), subscription);
  assert.throws(() => validateSubscription({ ...subscription, pushToken: "" }));
  assert.throws(() => validateSubscription({ ...subscription, announcementsEnabled: "yes" }));
  assert.equal(validateSubscription({ ...subscription, announcementsEnabled: false, pushToken: "" }).enabled, false);
});
test("recipient selection separates environments, opt-outs, and duplicate tokens", () => {
  const records = [subscription, { ...subscription, revision: 2 },
    { ...subscription, pushToken: "b".repeat(64), announcementsEnabled: false },
    { ...subscription, pushToken: "c".repeat(64), announcementsEnabled: undefined },
    { ...subscription, pushToken: "d".repeat(64), environment: "sandbox" as const }];
  assert.deepEqual(announcementRecipients(records, "production"), [records[1]]);
  assert.equal(announcementRecipients(records, "sandbox").length, 1);
});
test("payload limits count UTF-8 bytes and announcements do not impersonate service alerts", () => {
  const announcement = validateAnnouncement({ title: " Maintenance ", body: " Details ", environment: "production" });
  const payload = JSON.parse(announcementPayload(announcement, "campaign"));
  assert.equal(payload.type, "app_announcement");
  assert.deepEqual(payload.aps, { alert: { title: "Maintenance", body: "Details" }, sound: "default" });
  assert.throws(() => validateAnnouncement({ ...announcement, body: "界".repeat(1500) }));
  assert.throws(() => validateAnnouncement({ ...announcement, title: " " }));
  assert.throws(() => validateAnnouncement({ ...announcement, environment: "all" }));
});
test("admin password is separate from the app secret; unauthorized and cross-site requests never access storage", async () => {
  const previous = process.env.ANNOUNCEMENT_ADMIN_SECRET;
  const password = "local-unit-test-password-of-at-least-32-characters";
  process.env.ANNOUNCEMENT_ADMIN_SECRET = password;
  const authorization = "Basic " + Buffer.from("admin:" + password).toString("base64");
  try {
    assert.equal(announcementAuthorized({ headers: { authorization: "Bearer app-secret" } } as IncomingMessage), false);
    assert.equal(announcementAuthorized({ headers: { authorization } } as IncomingMessage), true);
    const run = async (headers: Record<string, string>, method = "POST") => {
      const result = { statusCode: 0, headers: {} as Record<string, string>, body: "", setHeader(name: string, value: string) { this.headers[name] = value; }, end(body: string) { this.body = body; } };
      await handler({ method, headers } as IncomingMessage, result as unknown as ServerResponse);
      return result;
    };
    assert.equal((await run({})).statusCode, 401);
    assert.equal((await run({ authorization })).statusCode, 403);
    assert.equal((await run({ authorization, "x-announcement-request": "1", "sec-fetch-site": "cross-site" })).statusCode, 403);
    const page = await run({ authorization }, "GET");
    assert.equal(page.headers["Cache-Control"], "no-store");
    assert.ok(page.body.includes("Preview & count recipients"));
    assert.ok(!page.body.includes(password));
    assert.equal((await run({ authorization }, "DELETE")).statusCode, 405);
  } finally {
    if (previous === undefined) delete process.env.ANNOUNCEMENT_ADMIN_SECRET;
    else process.env.ANNOUNCEMENT_ADMIN_SECRET = previous;
  }
});
