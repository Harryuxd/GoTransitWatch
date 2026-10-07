import type { IncomingMessage, ServerResponse } from "node:http";
import { assertAuthorized, handleError, readJsonBody, sendJson } from "../../lib/auth.js";
import { validateSubscription } from "../../lib/favourite-alerts.js";
import { saveAlertSubscription } from "../../lib/alert-subscription-store.js";
export default async function handler(req: IncomingMessage, res: ServerResponse): Promise<void> {
  try {
    if (req.method !== "POST") { sendJson(res, 405, { error: "Method not allowed" }); return; }
    assertAuthorized(req);
    const body = validateSubscription(await readJsonBody<unknown>(req));
    await saveAlertSubscription(body);
    sendJson(res, 200, { ok: true, enabled: body.enabled });
  } catch (error) { handleError(res, error); }
}
