import type { IncomingMessage, ServerResponse } from "node:http";
import { assertAuthorized, handleError, readJsonBody, sendJson } from "../../lib/auth.js";
import { validateSubscription } from "../../lib/favourite-alerts.js";
import { saveAlertSubscription, listAlertSubscriptions, isRejectedPushToken } from "../../lib/alert-subscription-store.js";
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
    if ((body.enabled || body.announcementsEnabled) && await isRejectedPushToken(body.installationID, body.pushToken)) {
      // APNs already rejected this token: don't poll it again. The app asks iOS for a new one.
      console.log(`[favourite-alerts] registration refused: rejected token environment=${body.environment}`);
      sendJson(res, 200, { ok: true, enabled: false, tokenRejected: true });
      return;
    }
    await saveAlertSubscription(body);
    console.log(`[favourite-alerts] registration enabled=${body.enabled} lines=${body.lineCodes.length} stations=${body.stationCodes.length} buses=${body.busRouteCodes?.length ?? 0} environment=${body.environment}`);
    sendJson(res, 200, { ok: true, enabled: body.enabled });
  } catch (error) { handleError(res, error); }
}
