import type { Trip } from './trip-share';
import {
  originPlatformFromSchedule,
  platformFromNextService,
  platformFromUnionDepartures,
  torontoDateKey,
} from './metrolinx';
import {
  isScheduledPlatform,
  platformDisplayLabel,
} from './trip-platform-display';
import { loadTripSpine, type SpineStop } from './trip-spine';

export type TripLivePayload = {
  platform: string | null;
  platformLabel: string | null;
  platformScheduled: boolean;
  stops: SpineStop[] | null;
  checkedAt: number;
};

export async function loadTripLive(
  trip: Trip,
  env?: { METROLINX_API_KEY?: string },
): Promise<TripLivePayload> {
  const checkedAt = Math.floor(Date.now() / 1000);
  const isBus = trip.mode === 'bus';
  const empty: TripLivePayload = {
    platform: null,
    platformLabel: null,
    platformScheduled: false,
    stops: null,
    checkedAt,
  };

  const stops = trip.trip ? await loadTripSpine(trip, env, checkedAt) : null;

  if (!trip.trip) return { ...empty, stops };

  const today = torontoDateKey(checkedAt);
  const departDay = torontoDateKey(trip.depart);
  const liveFeedsEligible = departDay === today;

  let raw: string | null = null;

  if (liveFeedsEligible && trip.from.toUpperCase() === 'UN') {
    raw = await platformFromUnionDepartures(trip.trip, env);
  }

  if (!raw && liveFeedsEligible) {
    raw = await platformFromNextService(trip, env);
  }

  if (!raw) {
    raw = await originPlatformFromSchedule(
      trip.trip,
      trip.from,
      trip.depart,
      env,
    );
  }

  const platformLabel = platformDisplayLabel(raw, isBus);

  return {
    platform: raw,
    platformLabel: platformLabel ?? null,
    platformScheduled: raw ? isScheduledPlatform(raw) : false,
    stops,
    checkedAt,
  };
}
