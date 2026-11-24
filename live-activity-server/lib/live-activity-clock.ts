import type { ContentState } from "./types.js";
const swiftEpochOffset = 978_307_200;

/** Default freshness window: en-route / boarding pushes land about every minute at priority 10. */
export const DEFAULT_STALE_WINDOW_SECONDS = 120;

/** Mirrors LiveActivityClockPolicy: time boundaries and live-data freshness. */
export function liveActivityStaleDate(
  state: Pick<ContentState, "departureDate" | "arrivalDate">,
  now = Math.floor(Date.now() / 1000),
  hasLiveUpdate = true,
  windowSeconds = DEFAULT_STALE_WINDOW_SECONDS
): number {
  if (!hasLiveUpdate) return Math.floor(now - 1);
  const boundaries = [state.departureDate, state.arrivalDate]
    .map((date) => date + swiftEpochOffset)
    .filter((date) => Number.isFinite(date) && date > now);
  return Math.floor(Math.min(now + windowSeconds, ...boundaries));
}

/**
 * Stale date for a push-to-start card, matching the app's `LiveActivityClockPolicy.staleDate`:
 * the timetable holds until 5 min after polling starts (departure - 30m). It must always be
 * set: the Island's "1h 3m" text relies on this re-render to switch to a timer that stops at 0.
 */
export function liveActivityStartStaleDate(state: Parameters<typeof liveActivityStaleDate>[0],
  now = Math.floor(Date.now() / 1000)): number {
  const handoff = Math.floor(state.departureDate + swiftEpochOffset - 25 * 60);
  return handoff > now ? handoff : liveActivityStaleDate(state, now);
}

/**
 * Priority among concurrent Live Activities, matching the app's
 * `LiveActivityContentStateBuilder.relevanceScore`. A push without it falls back to the
 * default of 0, so the trip could lose the Dynamic Island to another Live Activity.
 */
export function liveActivityRelevanceScore(state: Parameters<typeof liveActivityStaleDate>[0],
  now = Math.floor(Date.now() / 1000)): number {
  const departure = state.departureDate + swiftEpochOffset;
  const target = now >= departure ? state.arrivalDate + swiftEpochOffset : departure;
  const score = 1 - Math.min(1, Math.max(0, (target - now) / (2 * 60 * 60)));
  return Number.isFinite(score) ? Math.max(0.05, Math.round(score * 1000) / 1000) : 0.05;
}
