import { createHash } from "node:crypto";
import { normalizeLocale, type SupportedLocale } from "./i18n/index.js";

export interface AlertSubscription {
  installationID: string;
  pushToken: string;
  environment: "sandbox" | "production";
  lineCodes: string[];
  stationCodes: string[];
  /** Followed GO bus route numbers (normalized, see `normalizeBusRoute`). Absent from older apps. */
  busRouteCodes?: string[];
  enabled: boolean;
  announcementsEnabled?: boolean;
  deliveredFingerprints: string[];
  updatedAt?: number;
  revision: number;
  locale?: SupportedLocale;
}
export interface FavouriteAlert {
  id: string;
  fingerprint: string;
  legacyFingerprint?: string;
  detail?: string;
  title: string;
  hasExplicitTitle?: boolean;
  body: string;
  lineCodes: string[];
  stationCodes: string[];
  /** Train lines from GO's own `Lines` tags, in feed order (no text matches). Used for labels only. */
  taggedLineCodes?: string[];
  /** Bus route codes from GO's `Lines` tags, in feed order. Used for labels only. */
  routeCodes?: string[];
}
const lines: Record<string, string> = {
  LW: "lakeshore west", LE: "lakeshore east", KI: "kitchener", MI: "milton",
  BR: "barrie", RH: "richmond hill", ST: "stouffville", UP: "up express",
};
const list = (value: unknown): unknown[] => value == null ? [] : Array.isArray(value) ? value : [value];
const object = (value: unknown): Record<string, unknown> => value && typeof value === "object" ? value as Record<string, unknown> : {};
const text = (value: unknown): string | undefined => typeof value === "string" ? value : undefined;
/** "019" → "19", "16a" → "16A": GO tags routes inconsistently, riders type them however. */
export const normalizeBusRoute = (code: string): string => {
  const raw = code.trim().toUpperCase();
  const match = /^0*(\d+)([A-Z]?)$/.exec(raw);
  return match ? `${match[1] === "" ? "0" : match[1]}${match[2]}` : raw;
};
const normalizeLine = (code: string): string => code.trim().toUpperCase() === "GT" ? "KI" : code.trim().toUpperCase();

/** Matches Swift's decoded ServiceAlert fingerprint, including decoder fallbacks. */
export function parseFavouriteAlerts(feed: unknown): FavouriteAlert[] {
  const root = object(feed);
  const errorCode = text(object(root.Metadata).ErrorCode);
  if (errorCode && errorCode !== "200" && errorCode !== "204") throw new Error(`Alerts feed ErrorCode ${errorCode}`);
  if (errorCode === "204") return [];
  if (!root.Messages || !("Message" in object(root.Messages))) throw new Error("Malformed alerts feed");
  return list(object(root.Messages).Message).map(raw => {
    const a = object(raw);
    const title = text(a.AlertTitle) ?? text(a.SubjectEnglish);
    const description = text(a.AlertDescription) ?? text(a.BodyEnglish);
    const start = text(a.StartDate) ?? text(a.PostedDateTime);
    const id = text(a.Code) ?? [title, description, start].filter(v => v !== undefined).join("|");
    const stableKey = text(a.Code)?.trim() || id;
    const legacyContent = [title, description, text(a.SubjectEnglish), text(a.BodyEnglish), text(a.PostedDateTime), start, text(a.EndDate), text(a.Status)]
      .map(v => v?.trim()).filter(Boolean).join("\u001e");
    const body = description ?? "Service alert affecting your line.";
    const content = [title, description, text(a.SubjectEnglish), text(a.BodyEnglish)]
      .map(v => v?.trim().replace(/\s+/gu, " ")).filter(Boolean).join("\u001e");
    const fingerprint = createHash("sha256").update(stableKey + "\u001e" + content).digest("hex");
    const legacyFingerprint = createHash("sha256").update(stableKey + "\u001e" + legacyContent).digest("hex");
    const corpus = [title, description, text(a.SubjectEnglish), text(a.BodyEnglish), text(a.AffectedLines)].filter(Boolean).join(" ").toLowerCase();
    const taggedCodes = list(a.Lines).map(v => normalizeLine(text(object(v).Code) ?? "")).filter(Boolean);
    const lineCodes = new Set(taggedCodes.filter(code => code in lines));
    for (const [code, name] of Object.entries(lines)) if (corpus.includes(name)) lineCodes.add(code);
    return {
      id, fingerprint, legacyFingerprint, detail: body, title: title ?? "Service alert", hasExplicitTitle: Boolean(title),
      body: Array.from(body).length > 180 ? Array.from(body).slice(0, 177).join("") + "…" : body,
      lineCodes: [...lineCodes],
      taggedLineCodes: [...new Set(taggedCodes.filter(code => code in lines))],
      routeCodes: [...new Set(taggedCodes.filter(code => !(code in lines) && /^\d+[A-Z]?$/.test(code)).map(normalizeBusRoute))],
      stationCodes: list(a.Stops).map(v => (text(object(v).Code) ?? "").trim().toUpperCase()).filter(Boolean),
    };
  });
}

export function matchingNewAlerts(subscription: AlertSubscription, alerts: FavouriteAlert[], delivered: string[]): FavouriteAlert[] {
  if (!subscription.enabled) return [];
  const seen = new Set([...delivered, ...subscription.deliveredFingerprints]);
  const lineCodes = new Set(subscription.lineCodes.map(normalizeLine));
  const stations = new Set(subscription.stationCodes.map(c => c.trim().toUpperCase()));
  const routes = new Set((subscription.busRouteCodes ?? []).map(normalizeBusRoute));
  return alerts.filter(a => !seen.has(a.fingerprint) && !(a.legacyFingerprint && seen.has(a.legacyFingerprint)) &&
    (a.lineCodes.some(c => lineCodes.has(c)) || a.stationCodes.some(c => stations.has(c)) ||
      (a.routeCodes ?? []).some(c => routes.has(normalizeBusRoute(c)))));
}

export function validateSubscription(raw: unknown): AlertSubscription {
  const b = object(raw);
  if (typeof b.installationID !== "string" || !/^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/i.test(b.installationID)) throw Object.assign(new Error("Invalid installationID"), { statusCode: 400 });
  if (!Number.isSafeInteger(b.revision) || Number(b.revision) <= 0) throw Object.assign(new Error("Invalid revision"), { statusCode: 400 });
  if (typeof b.enabled !== "boolean" || !["sandbox", "production"].includes(String(b.environment))) throw Object.assign(new Error("Invalid subscription settings"), { statusCode: 400 });
  if (b.announcementsEnabled !== undefined && typeof b.announcementsEnabled !== "boolean") throw Object.assign(new Error("Invalid announcements setting"), { statusCode: 400 });
  if ((b.enabled || b.announcementsEnabled) && (typeof b.pushToken !== "string" || !/^[a-f0-9]{32,512}$/i.test(b.pushToken))) throw Object.assign(new Error("Invalid APNs device token"), { statusCode: 400 });
  if (b.busRouteCodes !== undefined && (!Array.isArray(b.busRouteCodes) || b.busRouteCodes.length > 100 ||
    !b.busRouteCodes.every(v => typeof v === "string" && v.length <= 16))) throw Object.assign(new Error("Invalid busRouteCodes"), { statusCode: 400 });
  for (const key of ["lineCodes", "stationCodes", "deliveredFingerprints"]) {
    if (!Array.isArray(b[key]) || (b[key] as unknown[]).length > (key === "deliveredFingerprints" ? 500 : 100) || !(b[key] as unknown[]).every(v => typeof v === "string" && v.length <= 128)) throw Object.assign(new Error(`Invalid ${key}`), { statusCode: 400 });
  }
  return {
    installationID: b.installationID, pushToken: typeof b.pushToken === "string" ? b.pushToken : "",
    environment: b.environment as AlertSubscription["environment"], enabled: b.enabled,
    ...(b.announcementsEnabled !== undefined ? { announcementsEnabled: b.announcementsEnabled as boolean } : {}),
    lineCodes: [...new Set((b.lineCodes as string[]).map(normalizeLine))],
    stationCodes: [...new Set((b.stationCodes as string[]).map(c => c.trim().toUpperCase()))],
    ...(b.busRouteCodes !== undefined ? { busRouteCodes: [...new Set((b.busRouteCodes as string[]).map(normalizeBusRoute).filter(Boolean))] } : {}),
    deliveredFingerprints: b.deliveredFingerprints as string[], revision: Number(b.revision),
    ...(b.locale !== undefined ? { locale: normalizeLocale(b.locale) } : {}),
  };
}
