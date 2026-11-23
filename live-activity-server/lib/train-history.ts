/**
 * Our own train history: one permanent record per completed service day, built from the
 * public feed samples before they expire. Holds no rider data.
 */
import { normalizeTripNumber } from "./go-transit.js";
import type { ObservedTrip } from "./station-observations.js";

export interface TrainDay {
  tripNumber: string;
  startTime: string;
  lineCode: string;
  originCode?: string;
  destinationCode?: string;
  stationsObserved: number;
  /** Delay when first seen stopped at the last station it was observed at. Early running reads 0. */
  lastDelaySeconds: number;
  maxDelaySeconds: number;
  /** Same reading as `lastDelaySeconds` with early running negative; absent on older days. */
  lastSignedDelaySeconds?: number;
  /** Most reported car count. */
  cars?: number;
  /** Last platform posted at Union that day, such as "9 & 10". Never today's platform. */
  platform?: string;
}
export interface TrainHistoryDay {
  version: 1;
  day: string;
  generatedAt: string;
  /** False when nothing was observed; such a day adds nothing to any figure. */
  usable: boolean;
  trains: TrainDay[];
}

/** One compact record per day: "UN:0 EX:-20" by `LINE|TRIP|START`, in running order. */
export interface TrainStopsDay {
  version: 1;
  day: string;
  generatedAt: string;
  /** True when every delay is signed; otherwise early running may read 0. */
  signed: boolean;
  trains: Record<string, string>;
  /** When each Union platform was first seen and changed, by trip number. */
  platformPosts: Record<string, PlatformPosts>;
}
/** `posts` are [time first seen, platform]; the time is empty when it was posted before logging began. */
export interface PlatformPosts { departs: string; posts: Array<[string, string]> }

export const trainStopsKey = (day: string): string => `train-stops:v1:day:${day}`;
export const trainHistoryKey = (day: string): string => `train-history:v1:day:${day}`;
const MIN_STATIONS = 2;

type Sample = ObservedTrip["samples"][number];
/** Later readings at a station are time spent there. */
const firstReading = (stop: ObservedTrip): Sample => stop.samples.reduce((first, sample) => sample.at < first.at ? sample : first);

function mostReportedCars(stops: ObservedTrip[]): number | undefined {
  const counts = new Map<number, number>();
  for (const stop of stops) for (const [cars, n] of Object.entries(stop.cars ?? {})) counts.set(Number(cars), (counts.get(Number(cars)) ?? 0) + n);
  return [...counts].sort((a, b) => b[1] - a[1] || b[0] - a[0])[0]?.[0];
}

function groupTrains(records: ObservedTrip[], day: string): ObservedTrip[][] {
  const grouped = new Map<string, ObservedTrip[]>();
  for (const record of records) {
    if (record.serviceDay !== day || !record.samples.length) continue;
    const key = `${record.tripNumber}|${record.startTime}`;
    grouped.set(key, [...grouped.get(key) ?? [], record]);
  }
  return [...grouped.values()].filter(stops => stops.some(s => s.lineCode) && new Set(stops.map(s => s.stationCode)).size >= MIN_STATIONS);
}

export function buildTrainStopsDay(records: ObservedTrip[], day: string, now = new Date(),
  platformPosts: Record<string, PlatformPosts> = {}): TrainStopsDay {
  const trains: Record<string, string> = {};
  let signed = true;
  for (const stops of groupTrains(records, day)) {
    const line = stops.find(s => s.lineCode)!.lineCode;
    const readings = stops.map(s => ({ code: s.stationCode, sample: firstReading(s) })).sort((a, b) => a.sample.at.localeCompare(b.sample.at));
    trains[`${line}|${stops[0].tripNumber}|${stops[0].startTime}`] = readings.map(({ code, sample }) => {
      if (sample.signed == null) signed = false;
      return `${code}:${sample.signed ?? sample.delaySeconds}`;
    }).join(" ");
  }
  return { version: 1, day, generatedAt: now.toISOString(), signed: signed && Object.keys(trains).length > 0, trains, platformPosts };
}

export function buildTrainHistoryDay(records: ObservedTrip[], day: string, now = new Date(),
  platforms: Record<string, unknown> = {}): TrainHistoryDay {
  const trains: TrainDay[] = [];
  for (const stops of groupTrains(records, day)) {
    const lineCode = stops.find(s => s.lineCode)!.lineCode!;
    const stationsObserved = new Set(stops.map(s => s.stationCode)).size;
    const last = stops.map(firstReading).sort((a, b) => a.at.localeCompare(b.at)).at(-1)!;
    const cars = mostReportedCars(stops);
    const originCode = stops.find(s => s.originCode)?.originCode;
    const destinationCode = stops.find(s => s.destinationCode)?.destinationCode;
    trains.push({
      tripNumber: stops[0].tripNumber, startTime: stops[0].startTime, lineCode,
      ...(originCode ? { originCode } : {}), ...(destinationCode ? { destinationCode } : {}),
      stationsObserved, lastDelaySeconds: last.delaySeconds,
      ...(last.signed != null ? { lastSignedDelaySeconds: last.signed } : {}), ...(cars ? { cars } : {}),
      maxDelaySeconds: Math.max(...stops.flatMap(s => s.samples.map(sample => sample.delaySeconds))),
    });
  }
  // The board has no start time, so a number used twice in one day can't be told apart.
  const uses = new Map<string, number>();
  for (const train of trains) uses.set(normalizeTripNumber(train.tripNumber), (uses.get(normalizeTripNumber(train.tripNumber)) ?? 0) + 1);
  for (const train of trains) {
    const trip = normalizeTripNumber(train.tripNumber);
    // Redis returns a lone platform such as "9" as a number.
    if (platforms[trip] != null && uses.get(trip) === 1) train.platform = String(platforms[trip]);
  }
  trains.sort((a, b) => a.startTime.localeCompare(b.startTime) || a.tripNumber.localeCompare(b.tripNumber));
  return { version: 1, day, generatedAt: now.toISOString(), usable: trains.length > 0, trains };
}
