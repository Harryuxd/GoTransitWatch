const BASE_URL =
  'https://api.openmetrolinx.com/OpenDataAPI/api/V1';
const DEFAULT_KEY = '30027226';

export function apiKey(env?: { METROLINX_API_KEY?: string }) {
  return env?.METROLINX_API_KEY?.trim() || DEFAULT_KEY;
}

export async function metrolinxFetch(
  path: string,
  env?: { METROLINX_API_KEY?: string },
): Promise<unknown> {
  const url = new URL(BASE_URL + path);
  url.searchParams.set('key', apiKey(env));
  const response = await fetch(url.toString(), {
    headers: { Accept: 'application/json' },
    signal: AbortSignal.timeout(8000),
  });
  if (!response.ok) {
    throw new Error(`Metrolinx ${path} HTTP ${response.status}`);
  }
  return response.json();
}

export function stringValue(
  keys: string[],
  dict: Record<string, unknown>,
): string | null {
  for (const key of keys) {
    const value = dict[key];
    if (typeof value === 'string' && value.trim()) return value.trim();
    if (typeof value === 'number') return String(value);
  }
  return null;
}

export function findTripStopDictionaries(
  object: unknown,
): Array<Record<string, unknown>> {
  if (Array.isArray(object)) {
    return object.flatMap((item) => findTripStopDictionaries(item));
  }
  if (!object || typeof object !== 'object') return [];
  const dict = object as Record<string, unknown>;

  if (Array.isArray(dict.Trips)) {
    return dict.Trips.flatMap((trip) => findTripStopDictionaries(trip));
  }
  if (dict.Trips && typeof dict.Trips === 'object' && !Array.isArray(dict.Trips)) {
    return findTripStopDictionaries(dict.Trips);
  }
  if (Array.isArray(dict.Stops)) return dict.Stops as Array<Record<string, unknown>>;
  if (dict.Stops && typeof dict.Stops === 'object') {
    const stops = dict.Stops as Record<string, unknown>;
    if (Array.isArray(stops.Stop)) return stops.Stop as Array<Record<string, unknown>>;
  }
  if (Array.isArray(dict.Stop)) return dict.Stop as Array<Record<string, unknown>>;
  return [];
}

/** Rejects Metrolinx HHmm times mis-filed as platforms. */
export function normalizedPlatform(value: string | null | undefined): string | null {
  if (!value) return null;
  let trimmed = value.trim();
  if (!trimmed || trimmed === '-') return null;
  if (/^\d{4}$/.test(trimmed)) return null;

  const lower = trimmed.toLowerCase();
  if (lower.startsWith('zone ')) {
    const zone = trimmed.slice(5).trim();
    if (!zone || zone === '--' || zone === '—') return null;
    return trimmed;
  }
  return trimmed;
}

export function normalizeTripNumber(value: string): string {
  const stripped = value.trim().replace(/^0+/, '');
  return stripped.length === 0 ? '0' : stripped;
}

export function tripNumbersMatch(
  lhs: string | null | undefined,
  rhs: string | null | undefined,
): boolean {
  if (!lhs || !rhs) return false;
  const a = lhs.trim();
  const b = rhs.trim();
  if (!a || !b) return false;
  if (a.toLowerCase() === b.toLowerCase()) return true;
  return (
    normalizeTripNumber(a).toLowerCase() === normalizeTripNumber(b).toLowerCase()
  );
}

export function canonicalStopCode(code: string): string {
  return code.trim().toUpperCase();
}

/** Same composition as app `TripService.resolvedPlatform` / Schedule track lookup. */
export function composePlatformToken(
  actual: string | null,
  scheduled: string | null,
): string | null {
  const actualNorm = normalizedPlatform(actual);
  const scheduledNorm = normalizedPlatform(scheduled);
  if (actualNorm && scheduledNorm && actualNorm !== scheduledNorm) {
    return `${actualNorm} · was ${scheduledNorm}`;
  }
  if (actualNorm) return actualNorm;
  if (scheduledNorm) return `${scheduledNorm} · Scheduled`;
  return null;
}

export function trackPlatformToken(stop: Record<string, unknown>): string | null {
  const track = (stop.Track as Record<string, unknown> | undefined) ?? {};
  const actual = stringValue(['Actual'], track);
  const scheduled = stringValue(['Scheduled'], track);
  return composePlatformToken(actual, scheduled);
}

export function resolvedNextServicePlatform(trip: Record<string, unknown>): string | null {
  const actual = normalizedPlatform(stringValue(['ActualPlatform'], trip));
  const scheduled =
    normalizedPlatform(stringValue(['ScheduledPlatform'], trip)) ??
    normalizedPlatform(stringValue(['Platform'], trip));
  if (actual && scheduled && actual !== scheduled) {
    return `${actual} · was ${scheduled}`;
  }
  if (actual) return actual;
  if (scheduled) return `${scheduled} · Scheduled`;
  return scheduled;
}

export function torontoDateKey(epoch: number): string {
  return new Intl.DateTimeFormat('en-CA', {
    timeZone: 'America/Toronto',
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
  }).format(epoch * 1000);
}

export function scheduleDayKeys(departEpoch: number): string[] {
  const parts = new Intl.DateTimeFormat('en-GB', {
    timeZone: 'America/Toronto',
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
    hour: '2-digit',
    hourCycle: 'h23',
  }).formatToParts(departEpoch * 1000);
  const get = (type: string) => parts.find((p) => p.type === type)?.value ?? '';
  const y = get('year');
  const m = get('month');
  const d = get('day');
  const hour = Number(get('hour'));
  const key = `${y}${m}${d}`;
  if (hour < 4) {
    const prev = new Date((departEpoch - 86400) * 1000);
    const prevParts = new Intl.DateTimeFormat('en-GB', {
      timeZone: 'America/Toronto',
      year: 'numeric',
      month: '2-digit',
      day: '2-digit',
    }).formatToParts(prev);
    const py = prevParts.find((p) => p.type === 'year')?.value ?? '';
    const pm = prevParts.find((p) => p.type === 'month')?.value ?? '';
    const pd = prevParts.find((p) => p.type === 'day')?.value ?? '';
    return [key, `${py}${pm}${pd}`];
  }
  return [key];
}

export async function fetchTripScheduleJson(
  tripNumber: string,
  departEpoch: number,
  env?: { METROLINX_API_KEY?: string },
): Promise<unknown | null> {
  for (const day of scheduleDayKeys(departEpoch)) {
    try {
      return await metrolinxFetch(
        `/Schedule/Trip/${encodeURIComponent(day)}/${encodeURIComponent(tripNumber)}`,
        env,
      );
    } catch {
      // try next service day
    }
  }
  return null;
}

export async function originPlatformFromSchedule(
  tripNumber: string,
  fromStopCode: string,
  departEpoch: number,
  env?: { METROLINX_API_KEY?: string },
): Promise<string | null> {
  const target = canonicalStopCode(fromStopCode);
  const payload = await fetchTripScheduleJson(tripNumber, departEpoch, env);
  if (!payload) return null;
  try {
      const stops = findTripStopDictionaries(payload);
      for (const stop of stops) {
        const code =
          stringValue(['Code', 'StopCode'], stop) ?? '';
        if (canonicalStopCode(code) !== target) continue;
        const token = trackPlatformToken(stop);
        if (token) return token;
      }
  } catch {
    return null;
  }
  return null;
}

export async function platformFromUnionDepartures(
  tripNumber: string,
  env?: { METROLINX_API_KEY?: string },
): Promise<string | null> {
  try {
    const payload = (await metrolinxFetch(
      '/ServiceUpdate/UnionDepartures/All',
      env,
    )) as Record<string, unknown>;
    const trips =
      ((payload.AllDepartures as Record<string, unknown> | undefined)?.Trip as
        | Array<Record<string, unknown>>
        | undefined) ?? [];
    const needle = normalizeTripNumber(tripNumber).toUpperCase();
    for (const row of trips) {
      const rawTrip = stringValue(['TripNumber'], row);
      if (!rawTrip || normalizeTripNumber(rawTrip).toUpperCase() !== needle) {
        continue;
      }
      const platform = normalizedPlatform(stringValue(['Platform'], row));
      if (platform) return platform;
    }
  } catch {
    return null;
  }
  return null;
}

function minutesFromTransitRaw(raw: string | null): number | null {
  if (!raw) return null;
  const match = raw.match(/^(?:\d{4}-\d{2}-\d{2}[ T])?(\d{2}):?(\d{2})(?::\d{2})?$/);
  if (!match || Number(match[1]) > 47 || Number(match[2]) > 59) return null;
  return Number(match[1]) * 60 + Number(match[2]);
}

function torontoMinutes(epoch: number): number {
  const parts = new Intl.DateTimeFormat('en-GB', {
    timeZone: 'America/Toronto',
    hour: '2-digit',
    minute: '2-digit',
    hourCycle: 'h23',
  }).format(epoch * 1000);
  return minutesFromTransitRaw(parts) ?? 0;
}

export async function platformFromNextService(
  trip: {
    from: string;
    depart: number;
    trip?: string;
    line?: string;
  },
  env?: { METROLINX_API_KEY?: string },
): Promise<string | null> {
  if (!trip.trip) return null;
  try {
    const payload = (await metrolinxFetch(
      `/Stop/NextService/${encodeURIComponent(trip.from)}`,
      env,
    )) as Record<string, unknown>;
    const source = payload.NextService as Record<string, unknown> | undefined;
    if (source?.StopCode && String(source.StopCode) !== trip.from) return null;
    const lines = (Array.isArray(source?.Lines) ? source.Lines : []) as Array<
      Record<string, unknown>
    >;
    const services = lines.flatMap((line) => {
      const lineCode = stringValue(['LineCode'], line);
      const trips = line.Trips;
      const items = Array.isArray(trips)
        ? trips
        : trips && typeof trips === 'object'
          ? [trips as Record<string, unknown>]
          : [line];
      return items.map((item) => ({ ...item, LineCode: lineCode }));
    });

    const departDay = torontoDateKey(trip.depart);
    const departMin = torontoMinutes(trip.depart);

    for (const service of services) {
      if (
        !tripNumbersMatch(
          stringValue(['TripNumber'], service),
          trip.trip,
        )
      ) {
        continue;
      }
      const lineCode = stringValue(['LineCode'], service);
      if (trip.line && lineCode && lineCode !== trip.line) continue;
      const raw =
        stringValue(['ScheduledDepartureTime'], service) ??
        stringValue(['ScheduledTime'], service);
      const serviceDay = raw?.match(/^(\d{4}-\d{2}-\d{2})[ T]/)?.[1];
      if (serviceDay && serviceDay !== departDay) continue;
      const scheduled = minutesFromTransitRaw(raw);
      if (scheduled !== null) {
        const delta = Math.abs((scheduled % 1440) - (departMin % 1440));
        if (Math.min(delta, 1440 - delta) > 1) continue;
      }
      const platform = resolvedNextServicePlatform(service);
      if (platform) return platform;
    }
  } catch {
    return null;
  }
  return null;
}
