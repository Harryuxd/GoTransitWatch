import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { ImageResponse } from '@vercel/og';
import { parseTrip, origin, time, day, dateKey, headers } from '../lib/trip-share.mjs';

// Keep these in sync with LiveActivityTheme's WidgetInk / WidgetLime assets.
const ink = '#231F20', lime = '#B6DC79', muted = '#A39FA0';
const logo = `data:image/png;base64,${readFileSync(new URL('../assets/go-transit-white.png', import.meta.url)).toString('base64')}`;
const require = createRequire(import.meta.url);
const fonts = [400, 500, 600, 700].map(weight => ({
  name: 'Inter', weight, style: 'normal',
  data: readFileSync(require.resolve(`@fontsource/inter/files/inter-latin-${weight}-normal.woff`)),
}));
const el = (type, style, ...children) => ({ type, props: { style: { display: 'flex', ...style }, children: children.flat() } });
const train = `data:image/svg+xml;base64,${Buffer.from('<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24"><g fill="none" stroke="white" stroke-width="1.8" stroke-linecap="round"><rect x="5" y="3" width="14" height="16" rx="4"/><path d="M5 12h14M12 4v8M8 19l-2 3M16 19l2 3"/><path d="M8 15h1m6 0h1"/></g></svg>').toString('base64')}`;
const bus = `data:image/svg+xml;base64,${Buffer.from('<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24"><g fill="none" stroke="white" stroke-width="1.8" stroke-linecap="round"><rect x="4" y="3" width="16" height="16" rx="3"/><path d="M4 12h16M12 4v8M7 19v2m10-2v2M7 15h2m6 0h2M2 7v4m20-4v4"/></g></svg>').toString('base64')}`;
const arrow = `data:image/svg+xml;base64,${Buffer.from('<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24"><path d="M6 18L18 6M6 6h12v12" fill="none" stroke="#231F20" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round"/></svg>').toString('base64')}`;
const dots = () => Array.from({ length: 4 }, () => el('div', { width: 6, height: 6, borderRadius: 3, background: '#706C6D' }));

export function tripImage(trip) {
  const nextDay = dateKey(trip.depart) !== dateKey(trip.arrive);
  const station = (code, name, epoch, destination) => el('div', {
    flexDirection: 'column', width: 352, alignItems: destination ? 'flex-end' : 'flex-start', gap: 14,
  },
    el('div', { alignItems: 'baseline', gap: 12, fontSize: code.length > 3 ? 38 : 46, whiteSpace: 'nowrap' },
      ...(!destination ? [el('span', { fontWeight: 600 }, code.toUpperCase())] : []),
      el('span', { fontWeight: 500 }, time(epoch).replace(/a\.m\./, 'AM').replace(/p\.m\./, 'PM')),
      ...(destination ? [el('span', { fontWeight: 600 }, code.toUpperCase())] : [])),
    el('div', { fontSize: 26, fontWeight: 500, color: muted, textAlign: destination ? 'right' : 'left', lineHeight: 1.3, height: 72, flexShrink: 0 }, name.replace(/ GO$/, '').slice(0, 50)),
    ...(destination && nextDay ? [el('div', { fontSize: 22, color: muted }, day(trip.arrive))] : [])
  );
  return new ImageResponse(
    el('div', { width: '100%', height: '100%', flexDirection: 'column', background: ink, color: '#FFFFFF', fontFamily: 'Inter' },
      el('div', { flexDirection: 'column', height: 474, padding: '56px 56px 40px', position: 'relative', alignItems: 'center' },
        el('div', { position: 'absolute', top: 0, bottom: 0, left: 0, width: 12, background: trip.color }),
        el('div', { alignItems: 'center', gap: 12, fontSize: 28, fontWeight: 600, color: muted },
          { type: 'img', props: { src: logo, width: 56, height: 28, style: { objectFit: 'contain' } } }, 'GO transit watch'),
        el('div', { color: muted, fontSize: 26, fontWeight: 500, marginTop: 36 }, `${trip.lineName}${trip.trip ? ` · ${trip.trip}` : ''}`),
        el('div', { width: '100%', justifyContent: 'space-between', marginTop: 48, gap: 24 },
          station(trip.from, trip.fromName, trip.depart, false),
          el('div', { flexDirection: 'column', width: 208, alignItems: 'center', paddingTop: 10, gap: 20 },
            el('div', { alignItems: 'center', gap: 10 }, ...dots(), { type: 'img', props: { src: trip.mode === 'bus' ? bus : train, width: 36, height: 36 } }, ...dots()),
            el('div', { color: muted, fontSize: 24, fontWeight: 500 }, `${Math.max(1, Math.round((trip.arrive - trip.depart) / 60))} min`)),
          station(trip.to, trip.toName, trip.arrive, true)),
        el('div', { marginTop: 'auto', color: muted, fontSize: 24, fontWeight: 500 }, `${day(trip.depart)} · Toronto time`)),
      el('div', { height: 156, padding: '0 56px', background: lime, color: ink, alignItems: 'center', justifyContent: 'space-between' },
        el('div', { flexDirection: 'column', gap: 10 },
          el('div', { fontSize: 44, fontWeight: 700 }, 'Shared trip'),
          el('div', { fontSize: 26, fontWeight: 500 }, 'Open for departure updates')),
        { type: 'img', props: { src: arrow, width: 44, height: 44 } })
    ), { width: 1200, height: 630, fonts }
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
