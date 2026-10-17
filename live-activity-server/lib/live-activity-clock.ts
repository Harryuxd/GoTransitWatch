import type { ContentState } from "./types.js";
const swiftEpochOffset = 978_307_200;

/** Mirrors LiveActivityClockPolicy: time boundaries and live-data freshness. */
export function liveActivityStaleDate(
  state: Pick<ContentState, "departureDate" | "arrivalDate">,
  now = Math.floor(Date.now() / 1000),
  hasLiveUpdate = true
): number {
  if (!hasLiveUpdate) return Math.floor(now - 1);
  const boundaries = [state.departureDate, state.arrivalDate]
    .map((date) => date + swiftEpochOffset)
    .filter((date) => Number.isFinite(date) && date > now);
  return Math.floor(Math.min(now + 120, ...boundaries));
}
