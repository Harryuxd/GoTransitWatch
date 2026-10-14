/** America/Toronto civil time → Unix seconds (handles DST). */

export type CivilDateTime = {
  year: number;
  month: number;
  day: number;
  hour: number;
  minute: number;
  second: number;
};

const TZ = 'America/Toronto';

export function torontoParts(epoch: number): CivilDateTime {
  const parts = new Intl.DateTimeFormat('en-CA', {
    timeZone: TZ,
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
    hour: '2-digit',
    minute: '2-digit',
    second: '2-digit',
    hourCycle: 'h23',
  }).formatToParts(epoch * 1000);
  const num = (type: string) => Number(parts.find((p) => p.type === type)?.value ?? 0);
  return {
    year: num('year'),
    month: num('month'),
    day: num('day'),
    hour: num('hour'),
    minute: num('minute'),
    second: num('second'),
  };
}

export function torontoCivilToUnix(parts: CivilDateTime): number {
  const wantedAsUtcMs = Date.UTC(
    parts.year,
    parts.month - 1,
    parts.day,
    parts.hour,
    parts.minute,
    parts.second,
  );
  let guess = wantedAsUtcMs;
  for (let i = 0; i < 4; i++) {
    const got = torontoParts(Math.floor(guess / 1000));
    const targetMs = Date.UTC(
      got.year,
      got.month - 1,
      got.day,
      got.hour,
      got.minute,
      got.second,
    );
    const delta = wantedAsUtcMs - targetMs;
    if (delta === 0) break;
    guess += delta;
  }
  return Math.floor(guess / 1000);
}

export function parseTransitDateTime(
  raw: string | null | undefined,
  referenceEpoch: number,
): number | null {
  if (!raw) return null;
  const trimmed = raw.trim();
  const full = trimmed.match(
    /^(\d{4})-(\d{2})-(\d{2})[ T](\d{1,2}):(\d{2})(?::(\d{2}))?/,
  );
  if (full) {
    return torontoCivilToUnix({
      year: Number(full[1]),
      month: Number(full[2]),
      day: Number(full[3]),
      hour: Number(full[4]),
      minute: Number(full[5]),
      second: full[6] ? Number(full[6]) : 0,
    });
  }
  const hm = trimmed.match(/^(\d{1,2}):(\d{2})(?::(\d{2}))?$/);
  if (!hm) return null;
  const ref = torontoParts(referenceEpoch);
  return torontoCivilToUnix({
    year: ref.year,
    month: ref.month,
    day: ref.day,
    hour: Number(hm[1]),
    minute: Number(hm[2]),
    second: hm[3] ? Number(hm[3]) : 0,
  });
}
