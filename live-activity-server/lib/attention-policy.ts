import type { ContentState, TripReminderPayload, NotificationPreferences } from "./types.js";

export interface AttentionHistory {
  platform?: string;
  delay?: number;
  boarded?: boolean;
  approaching?: boolean;
}
export interface AttentionAlert { title: string; body: string; sound: string }

/** Alert once per milestone; countdown and location refreshes remain silent. */
export function attentionUpdate(previous: ContentState, next: ContentState, payload: TripReminderPayload,
  history: AttentionHistory = {}, now = Date.now() / 1000 - 978307200,
  preferences: NotificationPreferences = { platforms: true, delays: true, milestones: true }) {
  const updated = { ...history };
  let alert: AttentionAlert | undefined;
  if (next.kind !== "tracking") return { alert, history: updated };
  const offer = (category: keyof NotificationPreferences, title: string, body: string) => {
    if (preferences[category]) alert ??= { title, body, sound: "default" };
  };
  const originIndex = next.stopCodes.indexOf(payload.fromCode);
  const departed = /departed/i.test(next.statusLabel) || (originIndex >= 0 && next.lastPassedIndex >= originIndex);
  const platform = next.fromPlatformText?.trim();
  const priorPlatform = history.platform ?? previous.fromPlatformText?.trim();
  if (!departed && platform && !/unknown|pending|^[-–]+$/i.test(platform)) {
    if (priorPlatform && platform !== priorPlatform) offer("platforms", `Platform Changed: ${platform}`, `${payload.fromName} to ${payload.toName}`);
    updated.platform = platform;
  }
  const detail = next.statusDetail?.match(/^\+(\d+)/);
  const delay = detail ? Number(detail[1]) : Math.floor((next.arrivalDate - payload.arrivalDate) / 60);
  if (delay >= 3 && /delay|late/i.test(next.statusLabel + (next.statusDetail?.startsWith("+") ? " delayed" : ""))
    && (history.delay === undefined || Math.abs(delay - history.delay) >= 3)) {
    offer("delays", `Delayed ${delay}m`, `${payload.fromName} to ${payload.toName}`);
    updated.delay = delay;
  }
  if (!departed && !history.boarded && (next.atStationCode === payload.fromCode || /boarding/i.test(next.statusLabel))) {
    offer("milestones", `Train Arrived at ${payload.fromName}`, "Prepare to board your train.");
    updated.boarded = true;
  }
  const remaining = next.arrivalDate - now;
  const destinationIndex = next.stopCodes.indexOf(payload.toCode);
  if (departed && !history.approaching && remaining > 0 && remaining <= 720
    && ((destinationIndex > 0 && next.lastPassedIndex === destinationIndex - 1) || remaining <= 300)) {
    offer("milestones", `Approaching ${payload.toName}`, `Arriving in ~${Math.ceil(remaining / 60)}m.`);
    updated.approaching = true;
  }
  return { alert, history: updated };
}
