import { readFileSync } from 'node:fs';
import { ImageResponse } from '@vercel/og';
import { parseTrip, origin, time, day, dateKey, headers } from '../lib/trip-share.mjs';

const icon = `data:image/png;base64,${readFileSync(new URL('../assets/app-icon.png', import.meta.url)).toString('base64')}`;
const el = (type, style, ...children) => ({ type, props: { style: { display: "flex", ...style }, children: children.flat() } });
export function tripImage(trip) {
  const compact = name => name.length > 48 ? `${name.slice(0, 47)}…` : name;
  const stationSize = Math.max(trip.fromName.length, trip.toName.length) > 28 ? 40 : 52;
  const nextDay = dateKey(trip.depart) !== dateKey(trip.arrive);
  return new ImageResponse(
    el('div', { width: '100%', height: '100%', display: 'flex', flexDirection: 'column', background: '#f6f7f3', padding: '48px 64px', color: '#20241f', fontFamily: 'sans-serif' },
      el('div', { display: 'flex', justifyContent: 'space-between', alignItems: 'center', fontSize: 28 },
        el('div', { display: 'flex', fontWeight: 700, alignItems: 'center', gap: 16 }, { type: 'img', props: { src: icon, width: 44, height: 44, style: { borderRadius: 10 } } }, 'Go train watch'),
        el('div', { display: 'flex', color: '#60675d', fontSize: 24 }, `${trip.lineName}${trip.trip ? ` · ${trip.trip}` : ''}`)),
      el('div', { display: 'flex', height: 8, background: trip.color, marginTop: 28, marginBottom: 28, flexShrink: 0 }),
      el('div', { display: 'flex', fontSize: 24, color: '#60675d', marginBottom: 24 }, day(trip.depart)),
      el('div', { display: 'flex', flexDirection: 'column', flex: 1, gap: 8, fontSize: stationSize, fontWeight: 700, lineHeight: 1.15 },
        el('div', { display: 'flex' }, compact(trip.fromName)),
        el('div', { display: 'flex', alignItems: 'center', gap: 20 }, el('span', { color: trip.color }, '→'), el('span', {}, compact(trip.toName)))),
      el('div', { display: 'flex', borderTop: '1px solid #d6dbd0', paddingTop: 24, alignItems: 'center', justifyContent: 'space-between' },
        el('div', { display: 'flex', flexDirection: 'column', gap: 8 }, el('div', { color: '#60675d', fontSize: 20 }, 'Departure'), el('div', { fontSize: 44 }, time(trip.depart))),
        el('div', { display: 'flex', fontSize: 32, color: '#60675d' }, '→'),
        el('div', { display: 'flex', flexDirection: 'column', gap: 8 }, el('div', { color: '#60675d', fontSize: 20 }, nextDay ? `Arrival · ${day(trip.arrive)}` : 'Arrival'), el('div', { fontSize: 44 }, time(trip.arrive))),
        el('div', { display: 'flex', flexDirection: 'column', fontSize: 20, color: '#60675d', gap: 8 }, el('div', {}, 'Toronto time'), el('div', {}, 'Open for updates')))
    ), { width: 1200, height: 630 }
  );
}
export default async function handler(req, res) {
  if (!['GET', 'HEAD'].includes(req.method)) { res.statusCode = 405; res.setHeader('Allow', 'GET, HEAD'); res.end(); return; }
  try {
    const trip = parseTrip(new URL(req.url, origin));
    const response = tripImage(trip);
    const body = Buffer.from(await response.arrayBuffer());
    headers(res, 'image/png', 'public, max-age=86400, s-maxage=604800');
    res.end(req.method === 'HEAD' ? undefined : body);
  } catch { headers(res, 'text/plain; charset=utf-8'); res.statusCode = 400; res.end('Trip preview unavailable'); }
}
