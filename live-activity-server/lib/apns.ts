import { liveActivityRelevanceScore, liveActivityStaleDate, liveActivityStartStaleDate } from "./live-activity-clock.js";
/**
 * APNs Live Activity push sender (JWT auth + content-state payload).
 *
 * Apple’s provider API is HTTP/2 only. Node’s undici `fetch` speaks HTTP/1.1
 * and fails with HTTPParserError when Apple returns binary SETTINGS frames —
 * so this module uses the built-in `node:http2` client instead.
 */

import http2 from "node:http2";
import { SignJWT, importPKCS8 } from "jose";
import type { ContentState } from "./types.js";
import { announcementPayload, type Announcement } from "./announcements.js";

let cachedToken: { value: string; expiresAt: number } | null = null;

export async function sendAnnouncementPush(a: Announcement, pushToken: string, campaignID: string): Promise<void> {
  const payload = announcementPayload(a, campaignID);
  if (Buffer.byteLength(payload) > 4096) throw new Error("Announcement exceeds Apple's 4KB limit");
  const { status, body } = await http2PostJSON({
    authority: apnsAuthority(a.environment), path: `/3/device/${pushToken}`,
    headers: {
      authorization: `bearer ${await apnsAuthToken()}`, "apns-push-type": "alert",
      "apns-topic": bundleId(), "apns-priority": "10", "apns-collapse-id": campaignID,
      "apns-expiration": String(Math.floor(Date.now() / 1000) + 3600),
      "content-type": "application/json", "content-length": Buffer.byteLength(payload),
    }, body: payload,
  });
  if (status !== 200) {
    let reason = body;
    try { reason = JSON.parse(body).reason ?? body; } catch { /* Preserve transport response. */ }
    throw new APNsAlertError(status, reason);
  }
}

function apnsAuthority(environment: "sandbox" | "production"): string {
  return environment === "production"
    ? "https://api.push.apple.com"
    : "https://api.sandbox.push.apple.com";
}

function bundleId(): string {
  return process.env.APNS_BUNDLE_ID?.trim() || "com.harryuxd.gotransittracker";
}

async function apnsAuthToken(): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  if (cachedToken && cachedToken.expiresAt - 120 > now) {
    return cachedToken.value;
  }

  const keyID = process.env.APNS_KEY_ID?.trim();
  const teamID = process.env.APNS_TEAM_ID?.trim();
  const privateKeyRaw = process.env.APNS_PRIVATE_KEY?.replace(/\\n/g, "\n").trim();
  if (!keyID || !teamID || !privateKeyRaw) {
    throw new Error("APNs credentials are not configured");
  }

  const privateKey = await importPKCS8(privateKeyRaw, "ES256");
  const token = await new SignJWT({})
    .setProtectedHeader({ alg: "ES256", kid: keyID })
    .setIssuer(teamID)
    .setIssuedAt(now)
    .setExpirationTime(now + 3600)
    .sign(privateKey);

  cachedToken = { value: token, expiresAt: now + 3600 };
  return token;
}

/**
 * POST one Live Activity update/end over a short-lived HTTP/2 session.
 * Opens a fresh connection per call so serverless invocations stay isolated.
 */
export async function sendLiveActivityUpdate(params: {
  pushToken: string;
  environment: "sandbox" | "production";
  contentState: ContentState;
  event: "update" | "end";
  priority: 5 | 10;
  dismissalDate?: number;
  hasLiveUpdate?: boolean;
  /** Seconds until the card greys out without another push (see keepAlivePlan). */
  staleWindowSeconds?: number;
  alert?: { title: string; body: string; sound: string };
}): Promise<ApnsDeliveryIDs> {
  const auth = await apnsAuthToken();
  const topic = `${bundleId()}.push-type.liveactivity`;
  const authority = apnsAuthority(params.environment);
  const path = `/3/device/${params.pushToken}`;

  const aps: Record<string, unknown> = {
    timestamp: Math.floor(Date.now() / 1000),
    event: params.event,
    "content-state": params.contentState,
    ...(params.alert ? { alert: params.alert } : {}),
  };
  if (params.event === "update") {
    aps["relevance-score"] = liveActivityRelevanceScore(params.contentState);
    aps["stale-date"] = liveActivityStaleDate(
      params.contentState, undefined, params.hasLiveUpdate, params.staleWindowSeconds
    );
  }
  if (params.event === "end") {
    aps["dismissal-date"] = params.dismissalDate ?? Math.floor(Date.now() / 1000) + 120;
  }

  const payload = JSON.stringify({ aps });

  const { status, body, headers } = await http2PostJSON({
    authority,
    path,
    headers: {
      authorization: `bearer ${auth}`,
      "apns-push-type": "liveactivity",
      "apns-topic": topic,
      "apns-priority": String(params.priority),
      "content-type": "application/json",
      "content-length": Buffer.byteLength(payload),
    },
    body: payload,
  });

  if (status !== 200) {
    throw new Error(`APNs ${params.event} failed HTTP ${status}: ${body}`);
  }
  return apnsDeliveryIDs(headers);
}

/**
 * APNs response IDs. `apns-unique-id` (sandbox only) looks up delivery to the device in
 * Apple's Push Notifications Console — accepted (HTTP 200) is not the same as shown.
 */
export interface ApnsDeliveryIDs {
  apnsID: string | null;
  uniqueID: string | null;
}

function apnsDeliveryIDs(headers: http2.IncomingHttpHeaders): ApnsDeliveryIDs {
  const read = (name: string) => {
    const value = headers[name];
    return typeof value === "string" && value.length > 0 ? value : null;
  };
  return { apnsID: read("apns-id"), uniqueID: read("apns-unique-id") };
}

export function formatApnsIDs(ids: ApnsDeliveryIDs): string {
  return [ids.apnsID ? `apnsID=${ids.apnsID}` : null, ids.uniqueID ? `uniqueID=${ids.uniqueID}` : null]
    .filter(Boolean)
    .join(" ");
}

/**
 * ActivityKit push-to-start: creates the Live Activity on the device without the app
 * running. `input-push-token` asks iOS to mint an update token for the new activity,
 * which the app then registers as a normal session (api/sessions).
 */
export async function sendLiveActivityStart(params: {
  pushToStartToken: string;
  environment: "sandbox" | "production";
  attributes: Record<string, unknown>;
  contentState: ContentState;
  alert: { title: string; body: string };
}): Promise<void> {
  const payload = JSON.stringify({
    aps: {
      timestamp: Math.floor(Date.now() / 1000),
      event: "start",
      "attributes-type": "TripReminderActivityAttributes",
      attributes: params.attributes,
      "content-state": params.contentState,
      "stale-date": liveActivityStartStaleDate(params.contentState),
      "relevance-score": liveActivityRelevanceScore(params.contentState),
      alert: params.alert,
      "input-push-token": 1,
    },
  });
  if (Buffer.byteLength(payload) > 4096) {
    throw new Error(`APNs start payload exceeds 4KB (${Buffer.byteLength(payload)} bytes)`);
  }
  const { status, body } = await http2PostJSON({
    authority: apnsAuthority(params.environment),
    path: `/3/device/${params.pushToStartToken}`,
    headers: {
      authorization: `bearer ${await apnsAuthToken()}`,
      "apns-push-type": "liveactivity",
      "apns-topic": `${bundleId()}.push-type.liveactivity`,
      "apns-priority": "10",
      "content-type": "application/json",
      "content-length": Buffer.byteLength(payload),
    },
    body: payload,
  });
  if (status !== 200) {
    throw new Error(`APNs start failed HTTP ${status}: ${body}`);
  }
}

/** Minimal HTTP/2 POST helper with request timeout (APNs is HTTP/2-only). */
function http2PostJSON(options: {
  authority: string;
  path: string;
  headers: Record<string, string | number>;
  body: string;
}): Promise<{ status: number; body: string; headers: http2.IncomingHttpHeaders }> {
  const requestTimeoutMs = 15_000;

  return new Promise((resolve, reject) => {
    const client = http2.connect(options.authority);
    let settled = false;

    let responseHeaders: http2.IncomingHttpHeaders = {};
    const finish = (error: Error | null, status = 0, body = "") => {
      if (settled) return;
      settled = true;
      clearTimeout(timer);
      // Destroy so the serverless isolate does not keep the TLS socket open.
      if (!client.closed) {
        client.close();
      }
      if (error) reject(error);
      else resolve({ status, body, headers: responseHeaders });
    };

    const timer = setTimeout(() => {
      finish(new Error("APNs HTTP/2 request timed out"));
    }, requestTimeoutMs);

    client.on("error", (error) => {
      finish(error instanceof Error ? error : new Error(String(error)));
    });

    const req = client.request({
      ":method": "POST",
      ":scheme": "https",
      ":path": options.path,
      ...options.headers,
    });

    let status = 0;
    let responseBody = "";

    req.setEncoding("utf8");
    req.on("response", (headers) => {
      status = Number(headers[":status"] ?? 0);
      responseHeaders = headers;
    });
    req.on("data", (chunk) => {
      responseBody += chunk;
    });
    req.on("end", () => {
      finish(null, status, responseBody);
    });
    req.on("error", (error) => {
      finish(error instanceof Error ? error : new Error(String(error)));
    });

    req.end(options.body);
  });
}

export function contentStatePayloadSizeBytes(contentState: ContentState): number {
  return Buffer.byteLength(JSON.stringify(contentState), "utf8");
}

export function assertContentStateSize(contentState: ContentState): void {
  const bytes = contentStatePayloadSizeBytes(contentState);
  if (bytes > 4096) {
    throw new Error(`ContentState exceeds 4KB (${bytes} bytes)`);
  }
}

export class APNsAlertError extends Error {
  constructor(public status: number, public reason: string) {
    super(`APNs alert HTTP ${status}: ${reason}`);
  }
  get invalidDeviceToken(): boolean {
    return this.status === 410 || this.reason === "BadDeviceToken";
  }
}

/** Ordinary trip notification: shows a banner without expanding the Live Activity. */
export async function sendTripNotificationPush(params: {
  pushToken: string;
  environment: "sandbox" | "production";
  title: string;
  body: string;
  sound: string;
  collapseID: string;
}): Promise<void> {
  const payload = JSON.stringify({
    aps: {
      alert: { title: params.title, body: params.body }, sound: params.sound,
      category: "GO_TRACKED_TRIP", "interruption-level": "active", "relevance-score": 0.9,
    },
    type: "trip_milestone", source: "live_activity_remote",
  });
  const { status, body } = await http2PostJSON({
    authority: apnsAuthority(params.environment), path: `/3/device/${params.pushToken}`,
    headers: {
      authorization: `bearer ${await apnsAuthToken()}`, "apns-push-type": "alert",
      "apns-topic": bundleId(), "apns-priority": "10", "apns-collapse-id": params.collapseID,
      "apns-expiration": String(Math.floor(Date.now() / 1000) + 900),
      "content-type": "application/json", "content-length": Buffer.byteLength(payload),
    }, body: payload,
  });
  if (status !== 200) {
    let reason = body;
    try { reason = JSON.parse(body).reason ?? body; } catch { /* Preserve transport response. */ }
    throw new APNsAlertError(status, reason);
  }
}

/** Ordinary alert push, independent of an ActivityKit session or a running app. */
export async function sendFavouriteAlertPush(params: {
  pushToken: string;
  environment: "sandbox" | "production";
  title: string;
  body: string;
  alertIDs: string[];
  alertDetail?: string;
  collapseID: string;
}): Promise<void> {
  const notification = {
    aps: {
      alert: { title: params.title, body: params.body }, sound: "default", badge: 1, "mutable-content": 1,
      category: "GO_TRACKED_TRIP", "interruption-level": "active", "relevance-score": 0.7,
    },
    type: "service_alert", source: "favourite_alert_remote",
    ...(params.alertIDs.length === 1 ? { alertID: params.alertIDs[0] } : { serviceAlertIDs: params.alertIDs.slice(0, 20).join(",") }),
  };
  const withDetail = JSON.stringify({ ...notification, alertDetail: params.alertDetail });
  const payload = Buffer.byteLength(withDetail) <= 4096 ? withDetail : JSON.stringify(notification);
  if (Buffer.byteLength(payload) > 4096) throw new Error("Favourite alert push exceeds 4KB");
  const { status, body } = await http2PostJSON({
    authority: apnsAuthority(params.environment), path: `/3/device/${params.pushToken}`,
    headers: {
      authorization: `bearer ${await apnsAuthToken()}`, "apns-push-type": "alert",
      "apns-topic": bundleId(), "apns-priority": "10", "apns-collapse-id": params.collapseID,
      "apns-expiration": String(Math.floor(Date.now() / 1000) + 3600),
      "content-type": "application/json", "content-length": Buffer.byteLength(payload),
    }, body: payload,
  });
  if (status !== 200) {
    let reason = body;
    try { reason = JSON.parse(body).reason ?? body; } catch { /* Preserve transport response. */ }
    throw new APNsAlertError(status, reason);
  }
}
