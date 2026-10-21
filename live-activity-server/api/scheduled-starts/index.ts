import type { IncomingMessage, ServerResponse } from "node:http";
import { assertAuthorized, handleError, readJsonBody, sendJson } from "../../lib/auth.js";
import { deleteScheduledStart, upsertScheduledStart } from "../../lib/scheduled-start-store.js";
import type { ScheduledStartBody } from "../../lib/types.js";

/** Register (POST) or cancel (DELETE ?sessionId=) a future Live Activity push-to-start. */
export default async function handler(req: IncomingMessage, res: ServerResponse): Promise<void> {
  try {
    if (req.method === "POST") {
      assertAuthorized(req);
      const body = await readJsonBody<ScheduledStartBody>(req);
      if (
        !body.sessionID || !body.pushToStartToken || !body.payload ||
        !body.attributes || !body.contentState || !Number.isFinite(body.startAt)
      ) {
        sendJson(res, 400, { error: "Missing scheduled start fields" });
        return;
      }
      const record = await upsertScheduledStart(body);
      sendJson(res, 200, { ok: true, sessionID: record.sessionID, startAt: record.startAt });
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
      await deleteScheduledStart(sessionID);
      sendJson(res, 200, { ok: true, sessionID });
      return;
    }

    sendJson(res, 405, { error: "Method not allowed" });
  } catch (error) {
    handleError(res, error);
  }
}
