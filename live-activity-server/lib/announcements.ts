import { createHash, timingSafeEqual } from "node:crypto";
import type { IncomingMessage } from "node:http";
import type { AlertSubscription } from "./favourite-alerts.js";

export type Announcement = { title: string; body: string; environment: "sandbox" | "production" };
export type AnnouncementCampaign = Announcement & { recipients: { id: string; tokenHash: string }[]; expiresAt: number };
export const tokenHash = (token: string) => createHash("sha256").update(token).digest("hex");

export async function deliverAnnouncementBatch(campaignID: string, campaign: AnnouncementCampaign, offset: number, deps: {
  claim: (hash: string) => Promise<boolean>;
  record: (hash: string, status: string) => Promise<unknown>;
  status: (hash: string) => Promise<string | null>;
  subscription: (id: string) => Promise<AlertSubscription | null>;
  send: (a: Announcement, token: string, id: string) => Promise<void>;
  rejected: (error: unknown, subscription: AlertSubscription) => Promise<boolean>;
}) {
  const batch = campaign.recipients.slice(offset, offset + 10);
  await Promise.all(batch.map(async recipient => {
    if (!await deps.claim(recipient.tokenHash)) return;
    const subscription = await deps.subscription(recipient.id);
    if (!subscription?.announcementsEnabled || subscription.environment !== campaign.environment || tokenHash(subscription.pushToken) !== recipient.tokenHash) {
      await deps.record(recipient.tokenHash, "skipped"); return;
    }
    try {
      await deps.send(campaign, subscription.pushToken, campaignID);
      await deps.record(recipient.tokenHash, "accepted");
    } catch (error) {
      // A timeout may occur after Apple accepted a push. Keep it claimed.
      if (await deps.rejected(error, subscription)) await deps.record(recipient.tokenHash, "failed");
    }
  }));
  const states = await Promise.all(batch.map(r => deps.status(r.tokenHash)));
  const count = (state: string) => states.filter(s => s === state).length;
  const nextOffset = offset + batch.length;
  return { nextOffset, total: campaign.recipients.length, done: nextOffset >= campaign.recipients.length,
    accepted: count("accepted"), failed: count("failed"), skipped: count("skipped"), unknown: count("unknown") };
}

export function announcementAuthorized(req: IncomingMessage): boolean {
  const secret = process.env.ANNOUNCEMENT_ADMIN_SECRET;
  if (!secret || secret.length < 32) return false;
  const header = req.headers.authorization ?? "";
  if (!header.startsWith("Basic ")) return false;
  const provided = Buffer.from(header.slice(6), "base64");
  const expected = Buffer.from(`admin:${secret}`);
  return provided.length === expected.length && timingSafeEqual(provided, expected);
}

export function validateAnnouncement(raw: unknown): Announcement {
  const a = raw as Partial<Announcement> | null;
  if (!a || typeof a.title !== "string" || !a.title.trim() || a.title.length > 120 ||
      typeof a.body !== "string" || !a.body.trim() || a.body.length > 1500 ||
      !["sandbox", "production"].includes(String(a.environment))) {
    throw Object.assign(new Error("Enter a title (1–120 characters), message (1–1500 characters), and environment."), { statusCode: 400 });
  }
  const result: Announcement = { title: a.title.trim(), body: a.body.trim(), environment: a.environment! };
  if (Buffer.byteLength(announcementPayload(result, "00000000-0000-0000-0000-000000000000")) > 4096) {
    throw Object.assign(new Error("Notification exceeds Apple's 4KB limit. Shorten the message."), { statusCode: 400 });
  }
  return result;
}

export function announcementPayload(a: Announcement, campaignID: string): string {
  return JSON.stringify({ aps: { alert: { title: a.title, body: a.body }, sound: "default" }, type: "app_announcement", campaignID });
}

// Latest registration wins when multiple installations share a token.
export function announcementRecipients(records: AlertSubscription[], environment: Announcement["environment"]): AlertSubscription[] {
  const devices = new Map<string, AlertSubscription>();
  for (const s of records) {
    if (s.environment !== environment || !s.pushToken) continue;
    const previous = devices.get(s.pushToken);
    if (!previous || (s.updatedAt ?? s.revision) >= (previous.updatedAt ?? previous.revision)) devices.set(s.pushToken, s);
  }
  return [...devices.values()].filter(s => s.announcementsEnabled === true);
}
