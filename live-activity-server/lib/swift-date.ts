/**
 * Swift JSONEncoder default Date encoding — reference date 2001-01-01 UTC.
 * Must match iOS ContentState Codable decoding exactly.
 *
 * Metrolinx clock strings are America/Toronto local time. Never treat them as UTC
 * or Live Activity ETAs shift by the EDT/EST offset (e.g. 11:09 → 7:09) and trips
 * falsely flip to Arrived.
 */

const SWIFT_REFERENCE_MS = Date.UTC(2001, 0, 1, 0, 0, 0, 0);
/** GO / Metrolinx schedules are Eastern Time. */
export const TRANSIT_TIME_ZONE = "America/Toronto";

export function encodeSwiftDate(date: Date): number {
  return (date.getTime() - SWIFT_REFERENCE_MS) / 1000;
}

export function decodeSwiftDate(value: number): Date {
  return new Date(SWIFT_REFERENCE_MS + value * 1000);
}

export function nowSwiftDate(): number {
  return encodeSwiftDate(new Date());
}

export function swiftDateFromUnix(unixSeconds: number): number {
  return encodeSwiftDate(new Date(unixSeconds * 1000));
}

export function unixFromSwiftDate(value: number): number {
  return decodeSwiftDate(value).getTime() / 1000;
}

export interface CivilDateTime {
  year: number;
  month: number;
  day: number;
  hour: number;
  minute: number;
  second: number;
}

/** Calendar parts of an absolute instant in America/Toronto. */
export function torontoParts(date: Date): CivilDateTime {
  const parts = new Intl.DateTimeFormat("en-CA", {
    timeZone: TRANSIT_TIME_ZONE,
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
    hour: "2-digit",
    minute: "2-digit",
    second: "2-digit",
    hourCycle: "h23",
  }).formatToParts(date);

  const num = (type: Intl.DateTimeFormatPartTypes): number => {
    const value = parts.find((part) => part.type === type)?.value;
    return value ? Number(value) : 0;
  };

  return {
    year: num("year"),
    month: num("month"),
    day: num("day"),
    hour: num("hour"),
    minute: num("minute"),
    second: num("second"),
  };
}

/**
 * Converts a Toronto civil datetime to a Swift AbsoluteTime seconds value.
 * Iteratively corrects UTC guess so DST (EDT/EST) is handled without deps.
 */
export function torontoCivilToSwift(parts: CivilDateTime): number {
  const wantedAsUtcMs = Date.UTC(
    parts.year,
    parts.month - 1,
    parts.day,
    parts.hour,
    parts.minute,
    parts.second
  );

  let utcMs = wantedAsUtcMs;
  for (let i = 0; i < 3; i += 1) {
    const shown = torontoParts(new Date(utcMs));
    const shownAsUtcMs = Date.UTC(
      shown.year,
      shown.month - 1,
      shown.day,
      shown.hour,
      shown.minute,
      shown.second
    );
    utcMs += wantedAsUtcMs - shownAsUtcMs;
  }

  return encodeSwiftDate(new Date(utcMs));
}

/** yyyyMMdd service day in Toronto for a Swift AbsoluteTime payload clock. */
export function formatTorontoScheduleDay(referenceSwift: number): string {
  const parts = torontoParts(decodeSwiftDate(referenceSwift));
  const y = String(parts.year);
  const m = String(parts.month).padStart(2, "0");
  const d = String(parts.day).padStart(2, "0");
  return `${y}${m}${d}`;
}
