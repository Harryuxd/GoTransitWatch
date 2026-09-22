import stations from './stations.json' with { type: 'json' };

/** Canonical public host for trip links, OG images, and Universal Links. */
export const origin = 'https://gotrainwatch.ca';
/** Legacy Vercel project URL — keep redirects and app decoding during migration. */
export const legacyOrigin = 'https://legal-site-azure.vercel.app';
export const lines = {
  LW: ['Lakeshore West', '#98002E'], LE: ['Lakeshore East', '#EE3124'],
  KI: ['Kitchener', '#008652'], BR: ['Barrie', '#003768'],
  RH: ['Richmond Hill', '#0097A9'], ST: ['Stouffville', '#7C4D25'], MI: ['Milton', '#F58220'],
};
const allowed = ['v', 'from', 'to', 'fromName', 'toName', 'depart', 'arrive', 'trip', 'line', 'mode'];
export function parseTrip(url) {
  if (url.href.length > 4096) throw new Error('This trip link is too long.');
  const p = url.searchParams;
  for (const key of p.keys()) if (p.getAll(key).length !== 1 || !allowed.includes(key)) throw new Error('This trip link is invalid.');
  const id = value => /^[A-Za-z0-9_-]{1,32}$/.test(value ?? '');
  if (p.get('v') !== '1' || !id(p.get('from')) || !id(p.get('to')) || p.get('from') === p.get('to')) throw new Error('This trip link is invalid.');
  for (const key of ['trip', 'line']) if (p.has(key) && !id(p.get(key))) throw new Error('This trip link is invalid.');
  for (const key of ['fromName', 'toName']) if (p.has(key) && (!p.get(key).trim() || p.get(key).length > 100 || /[\x00-\x1f\x7f]/.test(p.get(key)))) throw new Error('This trip link is invalid.');
  if (!['train', 'bus'].includes(p.get('mode'))) throw new Error('This trip link is invalid.');
  const depart = Number(p.get('depart')), arrive = Number(p.get('arrive'));
  if (!/^\d{10}$/.test(p.get('depart') ?? '') || !/^\d{10}$/.test(p.get('arrive') ?? '') || !Number.isSafeInteger(depart) || !Number.isSafeInteger(arrive) || depart < 1577836800 || arrive > 4102444800 || arrive <= depart || arrive - depart > 86400) throw new Error('This trip link has invalid times.');
  const canonical = new URL('/trip', origin);
  for (const key of allowed) if (p.has(key)) canonical.searchParams.set(key, p.get(key));
  const name = (code, label) => stations[code] ?? label ?? code;
  return {
    from: p.get('from'), to: p.get('to'), fromName: name(p.get('from'), p.get('fromName')),
    toName: name(p.get('to'), p.get('toName')), depart, arrive,
    trip: p.get('trip'), line: p.get('line'), mode: p.get('mode'),
    lineName: lines[p.get('line')]?.[0] ?? (p.get('mode') === 'bus' ? 'GO Bus' : 'GO Train'),
    color: lines[p.get('line')]?.[1] ?? '#236B43', url: canonical,
  };
}
export const escapeHTML = value => String(value).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
export const time = epoch => new Intl.DateTimeFormat('en-CA', { timeZone: 'America/Toronto', hour: 'numeric', minute: '2-digit', hour12: true }).format(epoch * 1000);
export const day = epoch => new Intl.DateTimeFormat('en-CA', { timeZone: 'America/Toronto', weekday: 'short', month: 'short', day: 'numeric', year: 'numeric' }).format(epoch * 1000);
export const dateKey = epoch => new Intl.DateTimeFormat('en-CA', { timeZone: 'America/Toronto', year: 'numeric', month: '2-digit', day: '2-digit' }).format(epoch * 1000);
export const title = trip => `${trip.fromName} → ${trip.toName}`;
export const description = trip => `${trip.lineName} · ${day(trip.depart)} · Departure ${time(trip.depart)} · Arrival ${time(trip.arrive)}. Times in Toronto.`;
export function appURL(trip, route = false) {
  const url = new URL(route ? 'gotransittracker://route' : 'gotransittracker://shared-trip');
  for (const [key, value] of trip.url.searchParams) if (!route || ['from', 'to'].includes(key)) url.searchParams.set(key, value);
  return url.href;
}
export function headers(res, type, cache = 'no-store') {
  res.setHeader('Content-Type', type);
  res.setHeader('Cache-Control', cache);
  res.setHeader('X-Content-Type-Options', 'nosniff');
  res.setHeader('Referrer-Policy', 'no-referrer');
  res.setHeader('X-Robots-Tag', 'noindex, nofollow');
}
