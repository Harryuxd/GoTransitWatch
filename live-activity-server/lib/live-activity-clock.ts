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
