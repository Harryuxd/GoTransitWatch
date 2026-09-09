/**
 * Push frequency policy — only send APNs when ContentState meaningfully changes.
 * Priority 10 is reserved for high-signal transitions (Apple throttles Live Activity pushes).
 */

import type { ContentState } from "./types.js";

export interface PushDecision {
  shouldPush: boolean;
  priority: 5 | 10;
  reason: string;
}

const MEANINGFUL_KEYS: Array<keyof ContentState> = [
  "statusLabel",
  "statusDetail",
  "departureDate",
  "arrivalDate",
  "fromPlatformText",
  "toPlatformText",
  "stopPlatforms",
  "isInMotion",
  "atStationCode",
  "atStationName",
  "prevStopCode",
  "nextStopCode",
  "lastPassedIndex",
  "trainDistanceToOriginKm",
];

export function diffContentState(previous: ContentState, next: ContentState): boolean {
  for (const key of MEANINGFUL_KEYS) {
    if (!valuesEqual(previous[key], next[key])) return true;
  }
  return false;
}

function valuesEqual(a: unknown, b: unknown): boolean {
  if (a === b) return true;
  if (typeof a === "number" && typeof b === "number") {
    if (Number.isNaN(a) && Number.isNaN(b)) return true;
    // Train distance: push when km changes by ~1 or crosses boarding threshold.
    return Math.abs(a - b) < 1;
  }
  return JSON.stringify(a) === JSON.stringify(b);
}

export function decidePush(previous: ContentState | null, next: ContentState): PushDecision {
  if (!previous) {
    return { shouldPush: true, priority: 10, reason: "initial" };
  }

  if (!diffContentState(previous, next)) {
    return { shouldPush: false, priority: 5, reason: "no-op" };
  }

  const highSignal =
    previous.statusLabel !== next.statusLabel ||
    previous.statusDetail !== next.statusDetail ||
    previous.fromPlatformText !== next.fromPlatformText ||
    previous.toPlatformText !== next.toPlatformText ||
    previous.lastPassedIndex !== next.lastPassedIndex ||
    Math.abs(previous.arrivalDate - next.arrivalDate) >= 60 ||
    Math.abs(previous.departureDate - next.departureDate) >= 60 ||
    next.statusLabel.toLowerCase().includes("arrived") ||
    next.statusLabel.toLowerCase().includes("delayed") ||
    next.statusLabel.toLowerCase().includes("cancelled") ||
    (previous.atStationCode !== next.atStationCode && next.atStationCode !== null);

  return {
    shouldPush: true,
    priority: highSignal ? 10 : 5,
    reason: highSignal ? "meaningful-change" : "minor-change",
  };
}

export function minPollIntervalMs(lastPushedAt: number | null): number {
  if (!lastPushedAt) return 0;
  const elapsed = Date.now() - lastPushedAt;
  // Floor just under the 15s tick so :00 / :15 / :30 / :45 pushes can all land.
  const floor = 12_000;
  return elapsed >= floor ? 0 : floor - elapsed;
}
