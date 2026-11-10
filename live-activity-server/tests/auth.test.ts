import assert from "node:assert/strict";
import type { IncomingMessage } from "node:http";
import { test } from "node:test";
import { assertCronAuthorized, handleError } from "../lib/auth.js";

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

test("server errors hide internal messages while client errors keep theirs", () => {
  const respond = (error: unknown) => {
    const res = { statusCode: 0, body: "", setHeader() {}, end(body?: string) { this.body = body ?? ""; } };
    handleError(res, error);
    return { status: res.statusCode, error: JSON.parse(res.body).error };
  };
  const original = console.error;
  console.error = () => {};
  try {
    assert.deepEqual(respond(new Error("redis://user:secret@host refused")), { status: 500, error: "Internal error" });
    assert.deepEqual(respond(Object.assign(new Error("Upstream down"), { statusCode: 503 })), { status: 503, error: "Internal error" });
    assert.deepEqual(respond(Object.assign(new Error("Invalid campaign"), { statusCode: 400 })), { status: 400, error: "Invalid campaign" });
  } finally { console.error = original; }
});
