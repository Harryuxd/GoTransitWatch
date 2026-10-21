import { stations } from './stations';

export const ORIGIN = 'https://gotransitwatch.ca';

export const lines: Record<string, [string, string]> = {
  LW: ['Lakeshore West', '#98002E'],
  LE: ['Lakeshore East', '#EE3124'],
  KI: ['Kitchener', '#008652'],
  BR: ['Barrie', '#003768'],
  RH: ['Richmond Hill', '#0097A9'],
  ST: ['Stouffville', '#7C4D25'],
  MI: ['Milton', '#F58220'],
};

const allowed = [
  'v',
  'from',
  'to',
  'fromName',
  'toName',
  'depart',
  'arrive',
  'trip',
  'line',
  'mode',
];

export type Trip = {
  from: string;
  to: string;
  fromName: string;
  toName: string;
  depart: number;
  arrive: number;
  trip?: string;
  line?: string;
  mode: string;
  lineName: string;
  color: string;
  url: URL;
};

export function parseTrip(url: URL): Trip {
  if (url.href.length > 4096) throw new Error('too long');
  const p = url.searchParams;
  for (const key of p.keys()) {
    if (p.getAll(key).length !== 1 || !allowed.includes(key)) {
      throw new Error('invalid');
    }
  }
  const id = (value: string | null) => /^[A-Za-z0-9_-]{1,32}$/.test(value ?? '');
  if (
    p.get('v') !== '1' ||
    !id(p.get('from')) ||
    !id(p.get('to')) ||
    p.get('from') === p.get('to')
  ) {
    throw new Error('invalid');
  }
  for (const key of ['trip', 'line']) {
    if (p.has(key) && !id(p.get(key))) throw new Error('invalid');
  }
  for (const key of ['fromName', 'toName']) {
    if (
      p.has(key) &&
      (!p.get(key)!.trim() ||
        p.get(key)!.length > 100 ||
        /[\x00-\x1f\x7f]/.test(p.get(key)!))
    ) {
      throw new Error('invalid');
    }
  }
  if (!['train', 'bus'].includes(p.get('mode')!)) throw new Error('invalid');
  const depart = Number(p.get('depart'));
  const arrive = Number(p.get('arrive'));
  if (
    !/^\d{10}$/.test(p.get('depart') ?? '') ||
    !/^\d{10}$/.test(p.get('arrive') ?? '') ||
    !Number.isSafeInteger(depart) ||
    !Number.isSafeInteger(arrive) ||
    depart < 1577836800 ||
    arrive > 4102444800 ||
    arrive <= depart ||
    arrive - depart > 86400
  ) {
    throw new Error('invalid times');
  }
  const canonical = new URL('/trip', ORIGIN);
  for (const key of allowed) {
    if (p.has(key)) canonical.searchParams.set(key, p.get(key)!);
  }
  const name = (code: string, label: string | null) =>
    stations[code] ?? label ?? code;
  const line = p.get('line');
  const mode = p.get('mode')!;
  return {
    from: p.get('from')!,
    to: p.get('to')!,
    fromName: name(p.get('from')!, p.get('fromName')),
    toName: name(p.get('to')!, p.get('toName')),
    depart,
    arrive,
    trip: p.get('trip') ?? undefined,
    line: line ?? undefined,
    mode,
    lineName: line && lines[line]?.[0]
      ? lines[line][0]
      : mode === 'bus'
        ? 'GO Bus'
        : 'GO Train',
    color: line && lines[line]?.[1] ? lines[line][1] : '#236B43',
    url: canonical,
  };
}

export const escapeHTML = (value: unknown) =>
  String(value).replace(/[&<>"']/g, (c) =>
    ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[
      c as '&' | '<' | '>' | '"' | "'"
    ]!,
  );

export const time = (epoch: number) =>
  new Intl.DateTimeFormat('en-CA', {
    timeZone: 'America/Toronto',
    hour: 'numeric',
    minute: '2-digit',
    hour12: true,
  }).format(epoch * 1000);

export const day = (epoch: number) =>
  new Intl.DateTimeFormat('en-CA', {
    timeZone: 'America/Toronto',
    weekday: 'short',
    month: 'short',
    day: 'numeric',
    year: 'numeric',
  }).format(epoch * 1000);

export const dateKey = (epoch: number) =>
  new Intl.DateTimeFormat('en-CA', {
    timeZone: 'America/Toronto',
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
  }).format(epoch * 1000);

export function compactHeadlineName(name: string): string {
  let trimmed = name.trim();
  if (trimmed.startsWith('Brampton Innovation District')) return 'Brampton';
  if (trimmed.endsWith(' GO')) trimmed = trimmed.slice(0, -3);
  return trimmed.replace(/ Station/g, '').trim();
}

export const title = (trip: Trip) =>
  `${compactHeadlineName(trip.fromName)} → ${compactHeadlineName(trip.toName)}`;

export const description = (trip: Trip) =>
  `${trip.lineName} · ${day(trip.depart)} · Departure ${time(trip.depart)} · Arrival ${time(trip.arrive)}. Times in Toronto.`;
