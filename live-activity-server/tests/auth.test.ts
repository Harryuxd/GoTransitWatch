import assert from "node:assert/strict";
import type { IncomingMessage } from "node:http";
import { test } from "node:test";
import { assertCronAuthorized } from "../lib/auth.js";

const request = (authorization?: string) => ({ headers: { authorization } }) as IncomingMessage;

test("cron requires its dedicated secret and fails closed without configuration", () => {
  const oldCron = process.env.CRON_SECRET;
  const oldPush = process.env.LIVE_ACTIVITY_PUSH_SECRET;
  try {
    process.env.CRON_SECRET = "test-cron";
    process.env.LIVE_ACTIVITY_PUSH_SECRET = "test-client";
    assert.doesNotThrow(() => assertCronAuthorized(request("Bearer test-cron")));
    for (const header of [undefined, "Bearer test-client", "Bearer incorrect", "Basic test-cron"]) {
      assert.throws(() => assertCronAuthorized(request(header)), { message: "Unauthorized cron", statusCode: 401 });
    }
    delete process.env.CRON_SECRET;
    assert.throws(() => assertCronAuthorized(request("Bearer test-client")), /CRON_SECRET is not configured/);
    delete process.env.LIVE_ACTIVITY_PUSH_SECRET;
    assert.throws(() => assertCronAuthorized(request()), /CRON_SECRET is not configured/);
  } finally {
    if (oldCron === undefined) delete process.env.CRON_SECRET;
    else process.env.CRON_SECRET = oldCron;
    if (oldPush === undefined) delete process.env.LIVE_ACTIVITY_PUSH_SECRET;
    else process.env.LIVE_ACTIVITY_PUSH_SECRET = oldPush;
  }
});
