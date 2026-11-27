/**
 * Shared TypeScript types mirroring Swift Codable contracts for ActivityKit push.
 */

export type TripLiveActivityKind = "tracking" | "reminder";

export type TripStatusKey =
  | "onTime"
  | "early"
  | "delayed"
  | "cancelled"
  | "boarding"
  | "departed"
  | "arrived"
  | "scheduled"
  | "trackingUnavailable";

export interface TripReminderPayload {
  id: string;
  routeLabel: string;
  fromCode: string;
  toCode: string;
  fromName: string;
  toName: string;
  /** Swift JSONEncoder default Date — seconds since 2001-01-01 UTC */
  departureDate: number;
  arrivalDate: number;
  lineName: string;
  lineCode: string | null;
  tripNumber: string | null;
  platformText: string | null;
  statusLabel: string;
  statusDetail: string | null;
  mode: string;
  stopCodes: string[] | null;
}

export interface ActivityAttributesPayload {
  sessionID: string;
  kind: TripLiveActivityKind;
  routeLabel: string;
  fromCode: string;
  toCode: string;
  fromName: string;
  toName: string;
  lineName: string;
  lineCode: string | null;
  tripNumber: string | null;
  fireDate: number;
}

/** APNs `aps.content-state` — must match TripReminderActivityAttributes.ContentState */
export interface ContentState {
  kind: TripLiveActivityKind;
  routeLabel: string;
  departureDate: number;
  arrivalDate: number;
  lineName: string;
  lineCode: string | null;
  statusLabel: string;
  statusDetail: string | null;
  statusKey?: TripStatusKey | null;
  fromPlatformText: string | null;
  toPlatformText: string | null;
  stopPlatforms: Record<string, string>;
  isInMotion: boolean | null;
  atStationCode: string | null;
  atStationName: string | null;
  prevStopCode: string | null;
  nextStopCode: string | null;
  stopCodes: string[];
  lastPassedIndex: number;
  trainLatitude: number | null;
  trainLongitude: number | null;
  trainDistanceToOriginKm: number | null;
  /** Swift reference seconds when this state's live data was fetched; lets the app skip older local refreshes. */
  observedAt?: number | null;
  /** GO assigned the boarding platform (Track.Actual / ActualPlatform), not just scheduled. Sticky once true. */
  fromPlatformConfirmed?: boolean | null;
  /** Timetable time (Swift reference date) per `stopCodes` entry; omitted when unknown. */
  stopTimes?: number[] | null;
  /** GO's predicted departure when `departureDate` is the rider's board-by time; detection uses this. */
  liveDepartureDate?: number | null;
  /** Timetable departure from the boarding stop; the stale-feed countdown falls back to it. */
  scheduledDepartureDate?: number | null;
}

export interface NotificationPreferences { platforms: boolean; delays: boolean; milestones: boolean; stopAnnouncements?: boolean }

export interface RegisterSessionBody {
  stopNotificationHistory?: { approachingStops: string[]; arrivedStops: string[]; boarded?: boolean };
  notificationPreferences?: NotificationPreferences;
  sessionID: string;
  pushToken: string;
  /** Ordinary APNs device token, for trip notifications that must not expand the Dynamic Island. */
  alertPushToken?: string | null;
  kind: TripLiveActivityKind;
  payload: TripReminderPayload;
  attributes: ActivityAttributesPayload;
  contentState: ContentState;
  environment: "sandbox" | "production";
  locale?: string;
}

export interface LiveActivitySession extends RegisterSessionBody {
  createdAt: number;
  updatedAt: number;
  lastPushedAt: number | null;
  lastContentState: ContentState;
  attentionHistory?: {
    platform?: string;
    delay?: number;
    boarded?: boolean;
    approaching?: boolean;
    arrived?: boolean;
    unverified?: boolean;
    unverifiedNotified?: boolean;
    cancelled?: boolean;
    approachingStops?: string[];
    arrivedStops?: string[];
  };
}

export interface TripSnapshot {
  /** False when no matching live trip was retrieved; cached data must not become fresh. */
  hasLiveUpdate?: boolean;
  /**
   * GO lost a train that is still in the timetable: the card counts down on scheduled
   * times (no position), so the push stays fresh even though hasLiveUpdate is false.
   */
  scheduleFallback?: boolean;
  departureDate: number;
  arrivalDate: number;
  statusLabel: string;
  statusDetail: string | null;
  statusKey?: TripStatusKey | null;
  fromPlatformText: string | null;
  toPlatformText: string | null;
  stopPlatforms: Record<string, string>;
  isInMotion: boolean | null;
  atStationCode: string | null;
  atStationName: string | null;
  prevStopCode: string | null;
  nextStopCode: string | null;
  /** From→to stops from Schedule/Trip when richer than the payload fallback. */
  corridorStopCodes?: string[];
  /** Timetable time per `corridorStopCodes` entry. */
  corridorStopTimes?: number[];
  trainLatitude?: number | null;
  trainLongitude?: number | null;
  trainDistanceToOriginKm?: number | null;
  /** Metrolinx has no record of this trip for the service day (absent from Schedule/Trip
   * and every live feed) — a "ghost train" we can't confirm is running. Internal only;
   * never serialized into the pushed ContentState. */
  isUnverifiedGhost?: boolean;
  /** See ContentState.fromPlatformConfirmed. */
  fromPlatformConfirmed?: boolean;
  /** Schedule/Trip timetable departure; unset when only the payload's time is known. */
  scheduledDepartureDate?: number;
}

/**
 * A saved trip departing too far out for an immediate Live Activity. The poll cycle
 * sends an ActivityKit push-to-start once `startAt` is reached (3h before departure).
 */
export interface ScheduledStartBody {
  sessionID: string;
  /** Device-wide ActivityKit push-to-start token (hex). */
  pushToStartToken: string;
  environment: "sandbox" | "production";
  locale?: string;
  /** Unix seconds when the Live Activity should appear. */
  startAt: number;
  payload: TripReminderPayload;
  /** Full Swift `TripReminderActivityAttributes`, JSON-encoded by the app; forwarded verbatim. */
  attributes: Record<string, unknown>;
  /** Initial ContentState from the app; refreshed from live data at start time when possible. */
  contentState: ContentState;
}

export interface ScheduledStart extends ScheduledStartBody {
  createdAt: number;
  attempts: number;
}
