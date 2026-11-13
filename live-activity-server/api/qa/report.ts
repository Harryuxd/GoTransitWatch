import type { IncomingMessage, ServerResponse } from "node:http";
import { assertCronAuthorized, handleError, sendJson } from "../../lib/auth.js";
import { readQAReport } from "../../lib/qa-runner.js";
import { observationServiceDay } from "../../lib/station-observations.js";

/** Shadow QA results. `?day=YYYY-MM-DD` (default: current service day), `&trip=<id or trip number>` adds the tick timeline. */
export default async function handler(req: IncomingMessage, res: ServerResponse): Promise<void> {
  if (req.method !== "GET") {
    sendJson(res, 405, { error: "Method not allowed" });
    return;
  }
  try {
    assertCronAuthorized(req);
    res.setHeader("Cache-Control", "no-store");
    const params = new URL(req.url ?? "/", "http://localhost").searchParams;
    const day = params.get("day")?.trim() || observationServiceDay(new Date());
    if (!/^\d{4}-\d{2}-\d{2}$/.test(day)) {
      sendJson(res, 400, { error: "day must be YYYY-MM-DD" });
      return;
    }
    const trip = params.get("trip")?.trim().slice(0, 16) || null;
    const report = await readQAReport(day, trip);
    if (!report) {
      sendJson(res, 404, { error: `No QA plan for ${day}` });
      return;
    }
    sendJson(res, 200, report);
  } catch (error) {
    handleError(res, error);
  }
}
