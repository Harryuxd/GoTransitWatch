import type { IncomingMessage, ServerResponse } from "node:http";
import { randomUUID } from "node:crypto";
import { announcementAuthorized, announcementRecipients, validateAnnouncement, deliverAnnouncementBatch, tokenHash, type AnnouncementCampaign } from "../../lib/announcements.js";
import { alertRedis, getAlertSubscription, listAnnouncementSubscriptions, deleteAlertSubscription } from "../../lib/alert-subscription-store.js";
import { APNsAlertError, sendAnnouncementPush } from "../../lib/apns.js";
import { handleError, readJsonBody, sendJson } from "../../lib/auth.js";
import { announcementPage } from "../../lib/announcement-page.js";

const key = (id: string) => `announcements:campaign:${id}`;
const bad = (message: string) => Object.assign(new Error(message), { statusCode: 400 });

export default async function handler(req: IncomingMessage, res: ServerResponse): Promise<void> {
  res.setHeader("Cache-Control", "no-store");
  res.setHeader("X-Frame-Options", "DENY");
  res.setHeader("X-Content-Type-Options", "nosniff");
  res.setHeader("Referrer-Policy", "no-referrer");
  if (!announcementAuthorized(req)) {
    res.setHeader("WWW-Authenticate", 'Basic realm="GO transit watch announcements", charset="UTF-8"');
    sendJson(res, 401, { error: "Sign in as admin with the announcement password." });
    return;
  }
  try {
    if (req.method === "GET") {
      res.setHeader("Content-Security-Policy", "default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; connect-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'");
      res.setHeader("Content-Type", "text/html; charset=utf-8");
      res.end(announcementPage);
      return;
    }
    if (req.method !== "POST") { sendJson(res, 405, { error: "Method not allowed" }); return; }
    // Cross-origin forms cannot set this header; no CORS access is granted.
    if (req.headers["x-announcement-request"] !== "1" || req.headers["sec-fetch-site"] === "cross-site") {
      sendJson(res, 403, { error: "Open the announcement page to perform this action." }); return;
    }
    if (Number(req.headers["content-length"] ?? 0) > 12000) throw bad("Request too large");
    const body = await readJsonBody<Record<string, unknown>>(req);
    if (body.action === "prepare") {
      const announcement = validateAnnouncement(body);
      const recipients = announcementRecipients(await listAnnouncementSubscriptions(), announcement.environment);
      const campaignID = randomUUID();
      const campaign: AnnouncementCampaign = { ...announcement, recipients: recipients.map(s => ({ id: s.installationID, tokenHash: tokenHash(s.pushToken) })), expiresAt: Date.now() + 3600000 };
      await alertRedis().set(key(campaignID), campaign, { ex: 3600 });
      sendJson(res, 200, { campaignID, recipients: recipients.length, ...announcement });
      return;
    }
    if (body.action === "test") {
      const announcement = validateAnnouncement(body);
      if (typeof body.token !== "string" || !/^[a-f0-9]{32,512}$/i.test(body.token)) throw bad("Enter an ordinary APNs device token for this environment.");
      await sendAnnouncementPush({ ...announcement, title: `[TEST] ${announcement.title}` }, body.token, randomUUID());
      sendJson(res, 200, { ok: true, message: "Test accepted by APNs. Check your device." });
      return;
    }
    if (body.action !== "send" || typeof body.campaignID !== "string" || !/^[a-f0-9-]{36}$/.test(body.campaignID)) throw bad("Invalid campaign");
    const offset = Number(body.offset);
    if (!Number.isSafeInteger(offset) || offset < 0) throw bad("Invalid batch offset");
    const redis = alertRedis();
    const campaign = await redis.get<AnnouncementCampaign>(key(body.campaignID));
    if (!campaign || campaign.expiresAt <= Date.now()) throw bad("Preview expired. Prepare a new announcement.");
    const statusKey = (hash: string) => `${key(body.campaignID as string)}:device:${hash}`;
    const result = await deliverAnnouncementBatch(body.campaignID, campaign, offset, {
      claim: async hash => !!await redis.set(statusKey(hash), "unknown", { nx: true, ex: 86400 }),
      record: (hash, status) => redis.set(statusKey(hash), status, { ex: 86400 }),
      status: hash => redis.get<string>(statusKey(hash)),
      subscription: getAlertSubscription,
      send: sendAnnouncementPush,
      rejected: async (error, subscription) => {
        if (!(error instanceof APNsAlertError)) return false;
        if (error.invalidDeviceToken) await deleteAlertSubscription(subscription.installationID, subscription.revision);
        return true;
      },
    });
    sendJson(res, 200, result);
  } catch (error) { handleError(res, error); }
}
