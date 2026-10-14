import type { Trip } from './trip-share';
import { compactHeadlineName } from './trip-share';
import { stations } from './stations';
import {
  fetchTripScheduleJson,
  findTripStopDictionaries,
  stringValue,
} from './metrolinx';
import { parseTransitDateTime } from './transit-time';

export type SpineStop = {
  code: string;
  name: string;
  epoch: number;
  isEndpoint: boolean;
  passed: boolean;
  notStopping: boolean;
};

type ParsedStop = {
  code: string;
  name: string;
  epoch: number;
  scheduledEpoch: number;
  passed: boolean;
  notStopping: boolean;
};

function stopCodesMatch(lhs: string, rhs: string): boolean {
  const a = lhs.trim().toUpperCase();
  const b = rhs.trim().toUpperCase();
  if (!a || !b) return false;
  if (a === b) return true;
  return a.startsWith(b) || b.startsWith(a);
}

function timelineStopHasPassed(status: string | null): boolean {
  if (!status) return false;
  const s = status.trim().toLowerCase();
  return ['x', 'departed', 'passed', 'past', 'completed', 'left'].includes(s);
}

function parseTimelineStop(
  dictionary: Record<string, unknown>,
  referenceEpoch: number,
): ParsedStop | null {
  const code = stringValue(['Code', 'StopCode', 'LocationCode'], dictionary);
  if (!code) return null;

  const name =
    stringValue(['PublicStopName', 'StopName', 'Name', 'LocationName'], dictionary) ??
    stations[code.toUpperCase()] ??
    code;

  const departureContainer = (dictionary.DepartureTime as Record<string, unknown>) ?? {};
  const arrivalContainer = (dictionary.ArrivalTime as Record<string, unknown>) ?? {};

  const scheduledRaw =
    stringValue(['Scheduled'], departureContainer) ??
    stringValue(['Scheduled'], arrivalContainer) ??
    stringValue(['ScheduledTime', 'sortingTime', 'SortingTime', 'Time'], dictionary);

  const computedRaw =
    stringValue(['Computed'], departureContainer) ??
    stringValue(['Computed'], arrivalContainer) ??
    stringValue(['ComputedTime', 'EstimatedTime', 'ActualTime'], dictionary);

  const scheduled = parseTransitDateTime(scheduledRaw, referenceEpoch);
  const actual = parseTransitDateTime(computedRaw, referenceEpoch);
  const primary =
    actual ??
    scheduled ??
    parseTransitDateTime(
      stringValue(['sortingTime', 'SortingTime', 'Time', 'DepartureTime'], dictionary),
      referenceEpoch,
    );
  if (primary === null) return null;

  const status = stringValue(['Status', 'DepartureStatus', 'StopStatus'], dictionary);
  const notStopping =
    String(dictionary.IsStopping ?? dictionary.isStopping ?? '1') === '0' ||
    String(dictionary.IsCancelled ?? dictionary.isCancelled ?? '0') === '1';

  return {
    code,
    name,
    epoch: primary,
    scheduledEpoch: scheduled ?? primary,
    passed: timelineStopHasPassed(status),
    notStopping,
  };
}

function normalizeTripScheduleDays(stops: ParsedStop[]): ParsedStop[] {
  if (stops.length < 2) return stops;
  let previous: number | null = null;
  const twelveHours = 12 * 3600;
  return stops.map((stop) => {
    let scheduled = stop.scheduledEpoch;
    if (previous !== null) {
      while (scheduled - previous < -twelveHours) {
        scheduled += 86400;
      }
    }
    previous = scheduled;
    const shift = scheduled - stop.scheduledEpoch;
    return {
      ...stop,
      scheduledEpoch: scheduled,
      epoch: stop.epoch + shift,
    };
  });
}

function sliceCorridor(
  stops: ParsedStop[],
  fromCode: string,
  toCode: string,
): ParsedStop[] {
  const from = fromCode.trim().toUpperCase();
  const to = toCode.trim().toUpperCase();
  const start = stops.findIndex((s) => stopCodesMatch(s.code, from));
  let end = -1;
  for (let i = stops.length - 1; i >= 0; i--) {
    if (stopCodesMatch(stops[i].code, to)) {
      end = i;
      break;
    }
  }
  if (start < 0 || end < 0) return [];
  const segment =
    start <= end ? stops.slice(start, end + 1) : stops.slice(end, start + 1).reverse();
  return segment;
}

function markPassedByTime(stops: ParsedStop[], now: number): ParsedStop[] {
  let progressIndex = -1;
  for (let i = 0; i < stops.length; i++) {
    if (stops[i].epoch <= now) progressIndex = i;
  }
  return stops.map((stop, index) => ({
    ...stop,
    passed:
      stop.passed ||
      (!stop.notStopping && (stop.epoch <= now || (progressIndex >= 0 && index <= progressIndex))),
  }));
}

export async function loadTripSpine(
  trip: Trip,
  env?: { METROLINX_API_KEY?: string },
  now = Math.floor(Date.now() / 1000),
): Promise<SpineStop[] | null> {
  if (!trip.trip) return null;
  const payload = await fetchTripScheduleJson(trip.trip, trip.depart, env);
  if (!payload) return null;

  const dictionaries = findTripStopDictionaries(payload);
  const parsed = normalizeTripScheduleDays(
    dictionaries
      .map((d) => parseTimelineStop(d, trip.depart))
      .filter((s): s is ParsedStop => s !== null),
  );
  const corridor = sliceCorridor(parsed, trip.from, trip.to);
  if (corridor.length < 2) return null;

  const withProgress = markPassedByTime(corridor, now);
  const last = withProgress.length - 1;

  return withProgress.map((stop, index) => ({
    code: stop.code,
    name: compactHeadlineName(stop.name),
    epoch: stop.epoch,
    isEndpoint: index === 0 || index === last,
    passed: stop.passed,
    notStopping: stop.notStopping,
  }));
}
