import type { IncomingMessage, ServerResponse } from "node:http";
import {
  assertAuthorized,
  handleError,
  readJsonBody,
  sendJson,
} from "../../lib/auth.js";
import {
  deleteSession,
  getSession,
  upsertSession,
} from "../../lib/session-store.js";
import type { RegisterSessionBody } from "../../lib/types.js";
import { assertContentStateSize } from "../../lib/apns.js";
import { deleteScheduledStart } from "../../lib/scheduled-start-store.js";
import { readDailyStats, recordActivityEndedByApp, recordActivityStarted } from "../../lib/live-activity-stats.js";

export default async function handler(req: IncomingMessage, res: ServerResponse): Promise<void> {
  try {
    if (req.method === "POST") {
      assertAuthorized(req);
      const body = await readJsonBody<RegisterSessionBody>(req);
      if (!body.sessionID || !body.pushToken || !body.contentState) {
        sendJson(res, 400, { error: "Missing session fields" });
        return;
      }
      assertContentStateSize(body.contentState);
      const session = await upsertSession(body);
      // The app re-registers on token refreshes; count only the first registration.
      if (session.createdAt === session.updatedAt) await recordActivityStarted(session);
      // A live session (started locally or by push-to-start) supersedes any pending start.
      await deleteScheduledStart(body.sessionID).catch(() => undefined);
      sendJson(res, 200, { ok: true, sessionID: session.sessionID });
      return;
    }

    if (req.method === "GET") {
      // Daily usage only: counts and distinct devices, never tokens or trips.
      assertAuthorized(req);
      const url = new URL(req.url ?? "/", "http://localhost");
      const days = Number(url.searchParams.get("days") ?? 30);
      res.setHeader("Cache-Control", "no-store");
      sendJson(res, 200, { days: await readDailyStats(Number.isFinite(days) ? days : 30) });
      return;
    }

    if (req.method === "DELETE") {
      assertAuthorized(req);
      const url = new URL(req.url ?? "/", "http://localhost");
      const sessionID = url.searchParams.get("sessionId") ?? url.searchParams.get("sessionID");
      if (!sessionID) {
        sendJson(res, 400, { error: "sessionId query parameter required" });
        return;
      }
      // Idempotent: app may unregister after cron already ended the session,
      // or before a push token was ever registered — "already gone" is success.
      const existing = await getSession(sessionID);
      await deleteSession(sessionID);
      if (existing) await recordActivityEndedByApp();
      sendJson(res, 200, { ok: true, sessionID, existed: Boolean(existing) });
      return;
    }

    sendJson(res, 405, { error: "Method not allowed" });
  } catch (error) {
    handleError(res, error);
  }
}
