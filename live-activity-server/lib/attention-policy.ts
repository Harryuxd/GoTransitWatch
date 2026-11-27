import type { ContentState, TripReminderPayload, NotificationPreferences } from "./types.js";
import { canonicalPassengerCode } from "./trip-updater.js";
import { STATION_NAMES } from "./station-names.js";
import { samePlatforms } from "./go-transit.js";
import { decodeSwiftDate, TRANSIT_TIME_ZONE } from "./swift-date.js";
import { msg, type SupportedLocale } from "./i18n/index.js";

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
/** The chime is reserved for "about to depart", "delayed" and "your stop is next"; other alerts use the system sound. */
const CHIME = "announcement-chime.caf";
/** `quiet` alerts go out as ordinary notifications so they don't expand the Dynamic Island.
 *  Only "Approaching …" (next stop / destination) alerts expand it. */
export interface AttentionAlert { title: string; body: string; sound: string; quiet?: boolean }

/** Alert once per milestone; countdown and location refreshes remain silent. */
export function attentionUpdate(previous: ContentState, next: ContentState, payload: TripReminderPayload,
  history: AttentionHistory = {}, now = Date.now() / 1000 - 978307200,
  preferences: NotificationPreferences = { platforms: true, delays: true, milestones: true },
  isUnverifiedGhost = false, locale: SupportedLocale | string = "en") {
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
        const isBus = payload.mode === "bus";
        alert = {
          title: msg(isBus ? "unconfirmed_bus.title" : "unconfirmed_train.title", locale),
          body: msg(isBus ? "unconfirmed_bus.body" : "unconfirmed_train.body", locale, { line: payload.lineName, from: payload.fromName, to: payload.toName }),
          sound: "default",
          quiet: true,
        };
      }
    }
    return { alert, history: updated };
  }
  // Trip reappeared in the feeds — re-arm the warning for any future disappearance.
  updated.unverified = false;
  const offer = (category: keyof NotificationPreferences, title: string, body: string, quiet = false, chime = false) => {
    // Builds before the stop-by-stop toggle synced don't send it; they keep following milestones.
    const enabled = category === "stopAnnouncements"
      ? preferences.stopAnnouncements ?? preferences.milestones
      : preferences[category];
    if (!enabled) return true;
    if (alert) return false;
    alert = { title, body, sound: chime ? CHIME : "default", ...(quiet ? { quiet } : {}) };
    return true;
  };
  // Confirmed cancellation (NextService status C, UP trip update): alert once, under Delay updates.
  // Riders who already got "Can't confirm" for this trip don't get a second alert. While the card
  // shows Cancelled, platform/boarding/arrival alerts would be noise, so nothing else fires.
  if (next.statusKey === "cancelled" || /cancel/i.test(next.statusLabel)) {
    if (!history.cancelled) {
      updated.cancelled = true;
      if (!history.unverifiedNotified && !history.unverified) {
        const isBus = payload.mode === "bus";
        offer("delays", msg("cancelled.title", locale),
          msg(isBus ? "cancelled_bus.body" : "cancelled_train.body", locale, { time: departureClock(payload.departureDate), line: payload.lineName, from: payload.fromName, to: payload.toName }), true);
      }
    }
    return { alert, history: updated };
  }
  const originIndex = next.stopCodes.indexOf(payload.fromCode);
  const departed = next.statusKey === "departed" || /departed/i.test(next.statusLabel) || (originIndex >= 0 && next.lastPassedIndex >= originIndex);
  const platform = next.fromPlatformText?.trim();
  const priorPlatform = history.platform ?? previous.fromPlatformText?.trim();
  if (!departed && platform && !/unknown|pending|^[-–]+$/i.test(platform)) {
    if (priorPlatform && !samePlatforms(platform, priorPlatform)) offer("platforms", msg("platform_changed.title", locale, { platform }), msg("route.body", locale, { from: payload.fromName, to: payload.toName }), true);
    updated.platform = platform;
  }
  const destinationIndex = next.stopCodes.indexOf(payload.toCode);
  const arrivedNow = next.statusKey === "arrived" || /arrived/i.test(next.statusLabel)
    || (destinationIndex >= 0 && next.lastPassedIndex >= destinationIndex);
  const detail = next.statusDetail?.match(/^\+(\d+)/);
  const delay = detail ? Number(detail[1]) : Math.floor((next.arrivalDate - payload.arrivalDate) / 60);
  if (delay >= 3 && !arrivedNow && !history.arrived
    && (next.statusKey === "delayed" || /delay|late/i.test(next.statusLabel + (next.statusDetail?.startsWith("+") ? " delayed" : "")))
    && shouldAlertDelay(delay, history.delay, departed)) {
    if (offer("delays", msg("delayed.title", locale, { minutes: delay }), msg("route.body", locale, { from: payload.fromName, to: payload.toName }), true, true)) updated.delay = delay;
  }
  const atOrigin = (state: ContentState) => state.atStationCode === payload.fromCode || state.statusKey === "boarding" || /boarding/i.test(state.statusLabel);
  if (!departed && !history.boarded && atOrigin(next)) {
    // "Arrived" only when we saw it pull in; one already at the platform is just boarding.
    const arrived = !atOrigin(previous);
    const isBus = payload.mode === "bus";
    const minutes = Math.ceil((next.departureDate - now) / 60);
    const titleKey = arrived ? (isBus ? "origin_arrived_bus.title" : "origin_arrived_train.title") : (isBus ? "origin_boarding_bus.title" : "origin_boarding_train.title");
    const bodyKey = arrived
      ? (minutes > 2 ? (isBus ? "origin_arrived_bus_mins.body" : "origin_arrived_train_mins.body") : (isBus ? "origin_arrived_bus_now.body" : "origin_arrived_train_now.body"))
      : (minutes > 2 ? "departs_mins.body" : "departs_now.body");
    if (offer("milestones", msg(titleKey, locale, { station: payload.fromName }), msg(bodyKey, locale, { minutes }), true, true)) updated.boarded = true;
  }
  const remaining = next.arrivalDate - now;
  if (departed && !history.approaching && remaining > 0 && remaining <= 720
    && ((destinationIndex > 0 && next.lastPassedIndex === destinationIndex - 1) || remaining <= 300)) {
    if (offer("milestones", msg("approaching.title", locale, { station: payload.toName }), msg("approaching_dest.body", locale, { minutes: Math.ceil(remaining / 60) }), false, true)) updated.approaching = true;
  }
  // Welcome to destination — fires once as the train reaches/arrives. Routed
  // through the same server push pipeline (rather than only the client's local
  // pre-scheduled fallback) so the arrival time + on-time/late note reflect the
  // live schedule even if the app was closed when a late delay was detected.
  if (arrivedNow && !history.arrived) {
    const diffSeconds = Math.round(next.arrivalDate - payload.arrivalDate);
    const diffMins = Math.max(1, Math.round(Math.abs(diffSeconds) / 60));
    const welcomeKey = diffSeconds >= 120 ? "welcome_late.body" : diffSeconds <= -120 ? "welcome_early.body" : "welcome_ontime.body";
    if (offer("milestones", msg("welcome.title", locale, { station: payload.toName }), msg(welcomeKey, locale, { minutes: diffMins }), true)) updated.arrived = true;
  }
  // Intermediate stops alert only on approach; the card itself shows when the train is stopped.
  const stops = intermediateStopNotificationCodes(next, payload, now);
  if (stops.approaching && !(history.approachingStops ?? []).includes(stops.approaching)) {
    const name = STATION_NAMES[stops.approaching] ?? stops.approaching;
    if (offer("stopAnnouncements", msg("approaching.title", locale, { station: name }), msg("next_stop.body", locale, { line: payload.lineName }))) {
      updated.approachingStops = [...(history.approachingStops ?? []), stops.approaching];
    }
  }
  return { alert, history: updated };
}

/**
 * GO re-predicts a late train's delay every minute, so a 3-minute step meant 17-26 alerts
 * on one trip (Nov 13 QA: 9029, 9026). Before departure the rider can still act on either
 * direction; on board only a materially worse arrival matters. Mirrors the iOS rule.
 */
export function shouldAlertDelay(delay: number, lastAlerted: number | undefined, departed: boolean): boolean {
  if (lastAlerted === undefined) return true;
  return departed ? delay - lastAlerted >= 10 : Math.abs(delay - lastAlerted) >= 5;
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
  const departed = state.statusKey === "departed" || /departed/i.test(state.statusLabel) || (origin >= 0 && state.lastPassedIndex >= origin)
    || (state.isInMotion === true && now >= (state.liveDepartureDate ?? state.departureDate) - 30);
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
