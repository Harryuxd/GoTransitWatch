import type { ContentState, TripReminderPayload, NotificationPreferences } from "./types.js";
import { canonicalPassengerCode } from "./trip-updater.js";
import { STATION_NAMES } from "./station-names.js";
import { decodeSwiftDate, TRANSIT_TIME_ZONE } from "./swift-date.js";

export interface AttentionHistory {
  platform?: string;
  delay?: number;
  boarded?: boolean;
  approaching?: boolean;
  arrived?: boolean;
  unverified?: boolean;
  /** The hedged "Can't confirm" alert went out; unlike `unverified` it never re-arms. */
  unverifiedNotified?: boolean;
  /** The card has shown Cancelled; sticky so a flapping status can't alert twice. */
  cancelled?: boolean;
  approachingStops?: string[];
  arrivedStops?: string[];
}

const departureClock = (swift: number) => new Intl.DateTimeFormat("en-US", {
  timeZone: TRANSIT_TIME_ZONE, hour: "numeric", minute: "2-digit",
}).format(decodeSwiftDate(swift));
/** `quiet` alerts go out as ordinary notifications so they don't expand the Dynamic Island. */
export interface AttentionAlert { title: string; body: string; sound: string; quiet?: boolean }

/** Alert once per milestone; countdown and location refreshes remain silent. */
export function attentionUpdate(previous: ContentState, next: ContentState, payload: TripReminderPayload,
  history: AttentionHistory = {}, now = Date.now() / 1000 - 978307200,
  preferences: NotificationPreferences = { platforms: true, delays: true, milestones: true },
  isUnverifiedGhost = false) {
  const updated = { ...history };
  let alert: AttentionAlert | undefined;
  if (next.statusDetail === "Scheduled times") return { alert, history: updated };
  if (next.kind !== "tracking") return { alert, history: updated };

  // Ghost train — Metrolinx has no record of this trip for the service day. Warn once (hedged:
  // we can't prove it's cancelled, only that GO isn't reporting it) so a closed-app rider isn't
  // walking to the station for a train that may not be running. Skip the per-event checks below.
  if (isUnverifiedGhost) {
    if (!history.unverified) {
      updated.unverified = true;
      // A trip already reported cancelled doesn't also get the hedged warning.
      if (preferences.milestones && !history.cancelled) {
        updated.unverifiedNotified = true;
        alert = {
          title: "Can't confirm your train",
          body: `GO isn't reporting the ${payload.lineName} train from ${payload.fromName} to ${payload.toName} right now. It may be cancelled or running off-schedule — check GO Transit before you head out.`,
          sound: "announcement-chime.caf",
          quiet: true,
        };
      }
    }
    return { alert, history: updated };
  }
  // Trip reappeared in the feeds — re-arm the warning for any future disappearance.
  updated.unverified = false;
  const offer = (category: keyof NotificationPreferences, title: string, body: string, quiet = false) => {
    // Builds before the stop-by-stop toggle synced don't send it; they keep following milestones.
    const enabled = category === "stopAnnouncements"
      ? preferences.stopAnnouncements ?? preferences.milestones
      : preferences[category];
    if (!enabled) return true;
    if (alert) return false;
    alert = { title, body, sound: "announcement-chime.caf", ...(quiet ? { quiet } : {}) };
    return true;
  };
  // Confirmed cancellation (NextService status C, UP trip update): alert once, under Delay updates.
  // Riders who already got "Can't confirm" for this trip don't get a second alert. While the card
  // shows Cancelled, platform/boarding/arrival alerts would be noise, so nothing else fires.
  if (/cancel/i.test(next.statusLabel)) {
    if (!history.cancelled) {
      updated.cancelled = true;
      if (!history.unverifiedNotified && !history.unverified) {
        const vehicle = payload.mode === "bus" ? "bus" : "train";
        offer("delays", "Trip cancelled",
          `GO has cancelled the ${departureClock(payload.departureDate)} ${payload.lineName} ${vehicle} from ${payload.fromName} to ${payload.toName}. Check the next departure.`);
      }
    }
    return { alert, history: updated };
  }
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
    if (offer("delays", `Delayed ${delay}m`, `${payload.fromName} to ${payload.toName}`)) updated.delay = delay;
  }
  if (!departed && !history.boarded && (next.atStationCode === payload.fromCode || /boarding/i.test(next.statusLabel))) {
    if (offer("milestones", `${payload.mode === "bus" ? "Bus" : "Train"} Arrived at ${payload.fromName}`, `Prepare to board your ${payload.mode === "bus" ? "bus" : "train"}.`, true)) updated.boarded = true;
  }
  const remaining = next.arrivalDate - now;
  const destinationIndex = next.stopCodes.indexOf(payload.toCode);
  if (departed && !history.approaching && remaining > 0 && remaining <= 720
    && ((destinationIndex > 0 && next.lastPassedIndex === destinationIndex - 1) || remaining <= 300)) {
    if (offer("milestones", `Approaching ${payload.toName}`, `Arriving in ~${Math.ceil(remaining / 60)}m.`)) updated.approaching = true;
  }
  // Welcome to destination — fires once as the train reaches/arrives. Routed
  // through the same server push pipeline (rather than only the client's local
  // pre-scheduled fallback) so the arrival time + on-time/late note reflect the
  // live schedule even if the app was closed when a late delay was detected.
  const arrivedNow = /arrived/i.test(next.statusLabel)
    || (destinationIndex >= 0 && next.lastPassedIndex >= destinationIndex);
  if (arrivedNow && !history.arrived) {
    const diffSeconds = Math.round(next.arrivalDate - payload.arrivalDate);
    const diffMins = Math.max(1, Math.round(Math.abs(diffSeconds) / 60));
    const timingNote = diffSeconds >= 120 ? `${diffMins}m late` : diffSeconds <= -120 ? `${diffMins}m early` : "on time";
    if (offer("milestones", `Welcome to ${payload.toName}!`, `Arrived (${timingNote}). Remember to tap off your PRESTO or card!`, true)) updated.arrived = true;
  }
  // Intermediate stops alert only on approach; the card itself shows when the train is stopped.
  const stops = intermediateStopNotificationCodes(next, payload, now);
  if (stops.approaching && !(history.approachingStops ?? []).includes(stops.approaching)) {
    const name = STATION_NAMES[stops.approaching] ?? stops.approaching;
    if (offer("stopAnnouncements", `Approaching ${name}`, `Next stop on the ${payload.lineName}.`)) {
      updated.approachingStops = [...(history.approachingStops ?? []), stops.approaching];
    }
  }
  return { alert, history: updated };
}

/** Mirrors the iOS notification resolver. Never infer an arrival from elapsed time. */
export function intermediateStopNotificationCodes(state: ContentState, payload: TripReminderPayload, now: number) {
  const codes = state.stopCodes.map(canonicalPassengerCode);
  const index = (code: string | null) => {
    const canonical = canonicalPassengerCode(code ?? "");
    return canonical ? codes.indexOf(canonical) : -1;
  };
  const origin = index(payload.fromCode), destination = index(payload.toCode);
  const empty = { approaching: null, reached: null };
  const departed = /departed/i.test(state.statusLabel) || (origin >= 0 && state.lastPassedIndex >= origin)
    || (state.isInMotion === true && now >= state.departureDate - 30);
  if (origin < 0 || destination <= origin + 1 || !departed || now >= state.arrivalDate) return empty;
  const at = index(state.atStationCode), prev = index(state.prevStopCode);
  if (state.isInMotion === false) {
    if (at > origin && at < destination && state.lastPassedIndex <= at && prev <= at) {
      return { approaching: null, reached: codes[at] };
    }
    return empty;
  }
  if (state.isInMotion !== true && prev < 0 && index(state.nextStopCode) < 0) return empty;
  // Use actual passenger progress; unequal station spacing makes a linear
  // timetable floor unsuitable for stop notification claims.
  let next = Math.max(state.lastPassedIndex, origin) + 1;
  next = Math.max(next, index(state.nextStopCode));
  if (state.isInMotion === true) next = Math.max(next, prev + 1, at + 1);
  return next > origin && next < destination && codes[next]
    ? { approaching: codes[next], reached: null } : empty;
}
