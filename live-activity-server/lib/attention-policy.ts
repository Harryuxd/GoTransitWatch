import type { ContentState, TripReminderPayload, NotificationPreferences } from "./types.js";

export interface AttentionHistory {
  platform?: string;
  delay?: number;
  boarded?: boolean;
  approaching?: boolean;
  arrived?: boolean;
  unverified?: boolean;
}
export interface AttentionAlert { title: string; body: string; sound: string }

/** Alert once per milestone; countdown and location refreshes remain silent. */
export function attentionUpdate(previous: ContentState, next: ContentState, payload: TripReminderPayload,
  history: AttentionHistory = {}, now = Date.now() / 1000 - 978307200,
  preferences: NotificationPreferences = { platforms: true, delays: true, milestones: true },
  isUnverifiedGhost = false) {
  const updated = { ...history };
  let alert: AttentionAlert | undefined;
  if (next.kind !== "tracking") return { alert, history: updated };

  // Ghost train — Metrolinx has no record of this trip for the service day. Warn once (hedged:
  // we can't prove it's cancelled, only that GO isn't reporting it) so a closed-app rider isn't
  // walking to the station for a train that may not be running. Skip the per-event checks below.
  if (isUnverifiedGhost) {
    if (!history.unverified) {
      updated.unverified = true;
      if (preferences.milestones) {
        alert = {
          title: "Can't confirm your train",
          body: `GO isn't reporting the ${payload.lineName} train from ${payload.fromName} to ${payload.toName} right now. It may be cancelled or running off-schedule — check GO Transit before you head out.`,
          sound: "default",
        };
      }
    }
    return { alert, history: updated };
  }
  // Trip reappeared in the feeds — re-arm the warning for any future disappearance.
  updated.unverified = false;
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
  // Welcome to destination — fires once as the train reaches/arrives. Routed
  // through the same server push pipeline (rather than only the client's local
  // pre-scheduled fallback) so the arrival time + on-time/late note reflect the
  // live schedule even if the app was closed when a late delay was detected.
  const arrivedNow = /arrived/i.test(next.statusLabel)
    || (destinationIndex >= 0 && next.lastPassedIndex >= destinationIndex);
  if (arrivedNow && !history.arrived) {
    updated.arrived = true;
    const diffSeconds = Math.round(next.arrivalDate - payload.arrivalDate);
    const diffMins = Math.max(1, Math.round(Math.abs(diffSeconds) / 60));
    const timingNote = diffSeconds >= 120 ? `${diffMins}m late` : diffSeconds <= -120 ? `${diffMins}m early` : "on time";
    offer("milestones", `Welcome to ${payload.toName}!`, `Arrived (${timingNote}). Remember to tap off your PRESTO or card!`);
  }
  return { alert, history: updated };
}
