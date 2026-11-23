/**
 * Our own train history: one permanent record per completed service day, built from the
 * public feed samples before they expire. Holds no rider data.
 */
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
}
export interface TrainHistoryDay {
  version: 1;
  day: string;
  generatedAt: string;
  /** False when nothing was observed; such a day adds nothing to any figure. */
  usable: boolean;
  trains: TrainDay[];
}

export const trainHistoryKey = (day: string): string => `train-history:v1:day:${day}`;
const MIN_STATIONS = 2;

export function buildTrainHistoryDay(records: ObservedTrip[], day: string, now = new Date()): TrainHistoryDay {
  const grouped = new Map<string, ObservedTrip[]>();
  for (const record of records) {
    if (record.serviceDay !== day || !record.samples.length) continue;
    const key = `${record.tripNumber}|${record.startTime}`;
    grouped.set(key, [...grouped.get(key) ?? [], record]);
  }
  const trains: TrainDay[] = [];
  for (const stops of grouped.values()) {
    const lineCode = stops.find(s => s.lineCode)?.lineCode;
    const stationsObserved = new Set(stops.map(s => s.stationCode)).size;
    if (!lineCode || stationsObserved < MIN_STATIONS) continue;
    const arrivals = stops
      .map(s => s.samples.reduce((first, sample) => sample.at < first.at ? sample : first))
      .sort((a, b) => a.at.localeCompare(b.at));
    const originCode = stops.find(s => s.originCode)?.originCode;
    const destinationCode = stops.find(s => s.destinationCode)?.destinationCode;
    trains.push({
      tripNumber: stops[0].tripNumber, startTime: stops[0].startTime, lineCode,
      ...(originCode ? { originCode } : {}), ...(destinationCode ? { destinationCode } : {}),
      stationsObserved, lastDelaySeconds: arrivals.at(-1)!.delaySeconds,
      maxDelaySeconds: Math.max(...stops.flatMap(s => s.samples.map(sample => sample.delaySeconds))),
    });
  }
  trains.sort((a, b) => a.startTime.localeCompare(b.startTime) || a.tripNumber.localeCompare(b.tripNumber));
  return { version: 1, day, generatedAt: now.toISOString(), usable: trains.length > 0, trains };
}
