import type { IncomingMessage, ServerResponse } from "node:http";
import { assertAuthorized, handleError, readJsonBody, sendJson } from "../../lib/auth.js";
import { reserveDataIssueSlot, sendDataIssueToDiscord, validateDataIssueReport } from "../../lib/data-issues.js";

function clientKey(req: IncomingMessage): string {
  const forwarded = req.headers["x-forwarded-for"];
  const first = (Array.isArray(forwarded) ? forwarded[0] : forwarded)?.split(",")[0]?.trim();
  return first || req.socket.remoteAddress || "unknown";
}

export default async function handler(req: IncomingMessage, res: ServerResponse): Promise<void> {
  try {
    if (req.method !== "POST") { sendJson(res, 405, { error: "Method not allowed" }); return; }
    assertAuthorized(req);
    const webhookURL = process.env.DATA_ISSUE_DISCORD_WEBHOOK_URL?.trim();
    if (!webhookURL) { sendJson(res, 503, { error: "Data issue reports are not configured" }); return; }
    const report = validateDataIssueReport(await readJsonBody<unknown>(req));
    if (!(await reserveDataIssueSlot(clientKey(req)))) {
      sendJson(res, 429, { error: "Too many reports — try again later" });
      return;
    }
    await sendDataIssueToDiscord(report, webhookURL);
    console.log(`[data-issues] forwarded report=${report.reportID} issues=${report.categories.length}`);
    sendJson(res, 200, { ok: true });
  } catch (error) { handleError(res, error); }
}
