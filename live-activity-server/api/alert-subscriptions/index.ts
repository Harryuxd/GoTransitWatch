import type { IncomingMessage, ServerResponse } from "node:http";
import { assertAuthorized, handleError, readJsonBody, sendJson } from "../../lib/auth.js";
import { validateSubscription } from "../../lib/favourite-alerts.js";
import { saveAlertSubscription, listAlertSubscriptions } from "../../lib/alert-subscription-store.js";
export default async function handler(req: IncomingMessage, res: ServerResponse): Promise<void> {
  try {
    if (req.method !== "POST" && req.method !== "GET") { sendJson(res, 405, { error: "Method not allowed" }); return; }
    assertAuthorized(req);
    if (req.method === "GET") {
      const subscriptions = await listAlertSubscriptions();
      res.setHeader("Cache-Control", "no-store");
      // Aggregate health only: never expose installation IDs or APNs tokens.
      sendJson(res, 200, {
        activeSubscriptions: subscriptions.filter(s => s.enabled).length,
        productionSubscriptions: subscriptions.filter(s => s.enabled && s.environment === "production").length,
        sandboxSubscriptions: subscriptions.filter(s => s.enabled && s.environment === "sandbox").length,
        latestRegistrationAt: Math.max(0, ...subscriptions.map(s => s.updatedAt ?? 0)),
      });
      return;
    }
    const body = validateSubscription(await readJsonBody<unknown>(req));
    await saveAlertSubscription(body);
    console.log(`[favourite-alerts] registration enabled=${body.enabled} lines=${body.lineCodes.length} stations=${body.stationCodes.length} environment=${body.environment}`);
    sendJson(res, 200, { ok: true, enabled: body.enabled });
  } catch (error) { handleError(res, error); }
}
