import { ImageResponse } from 'workers-og';
import type { Trip } from './trip-share';
import { dateKey, day, time } from './trip-share';
import { GO_LOGO_DATA_URL } from './logo';

const ink = '#231F20';
const lime = '#B6DC79';
const muted = '#A39FA0';

const train = `data:image/svg+xml;base64,${btoa(
  '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24"><g fill="none" stroke="white" stroke-width="1.8" stroke-linecap="round"><rect x="5" y="3" width="14" height="16" rx="4"/><path d="M5 12h14M12 4v8M8 19l-2 3M16 19l2 3"/><path d="M8 15h1m6 0h1"/></g></svg>',
)}`;

const bus = `data:image/svg+xml;base64,${btoa(
  '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24"><g fill="none" stroke="white" stroke-width="1.8" stroke-linecap="round"><rect x="4" y="3" width="16" height="16" rx="3"/><path d="M4 12h16M12 4v8M7 19v2m10-2v2M7 15h2m6 0h2M2 7v4m20-4v4"/></g></svg>',
)}`;

const arrow = `data:image/svg+xml;base64,${btoa(
  '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24"><path d="M6 18L18 6M6 6h12v12" fill="none" stroke="#231F20" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round"/></svg>',
)}`;

type El = {
  type: string;
  props: {
    style?: Record<string, unknown>;
    src?: string;
    width?: number;
    height?: number;
    children?: unknown;
  };
};

const el = (type: string, style: Record<string, unknown>, ...children: unknown[]): El => ({
  type,
  props: { style: { display: 'flex', ...style }, children: children.flat() },
});

const dots = () =>
  Array.from({ length: 4 }, () =>
    el('div', { width: 6, height: 6, borderRadius: 3, background: '#706C6D' }),
  );

let fontsPromise: Promise<
  { name: string; weight: number; style: 'normal'; data: ArrayBuffer }[]
> | null = null;

async function interFonts() {
  if (!fontsPromise) {
    fontsPromise = Promise.all(
      [400, 500, 600, 700].map(async (weight) => {
        const url = `https://cdn.jsdelivr.net/npm/@fontsource/inter@5.0.18/files/inter-latin-${weight}-normal.woff`;
        const data = await fetch(url).then((r) => {
          if (!r.ok) throw new Error(`font ${weight}`);
          return r.arrayBuffer();
        });
        return { name: 'Inter', weight, style: 'normal' as const, data };
      }),
    );
  }
  return fontsPromise;
}

export async function tripPreviewPng(trip: Trip): Promise<Response> {
  const nextDay = dateKey(trip.depart) !== dateKey(trip.arrive);
  const station = (
    code: string,
    name: string,
    epoch: number,
    destination: boolean,
  ) =>
    el(
      'div',
      {
        flexDirection: 'column',
        width: 352,
        alignItems: destination ? 'flex-end' : 'flex-start',
        gap: 14,
      },
      el(
        'div',
        {
          alignItems: 'baseline',
          gap: 12,
          fontSize: code.length > 3 ? 38 : 46,
          whiteSpace: 'nowrap',
        },
        ...(!destination ? [el('span', { fontWeight: 600 }, code.toUpperCase())] : []),
        el(
          'span',
          { fontWeight: 500 },
          time(epoch).replace(/a\.m\./, 'AM').replace(/p\.m\./, 'PM'),
        ),
        ...(destination ? [el('span', { fontWeight: 600 }, code.toUpperCase())] : []),
      ),
      el(
        'div',
        {
          fontSize: 26,
          fontWeight: 500,
          color: muted,
          textAlign: destination ? 'right' : 'left',
          lineHeight: 1.3,
          height: 72,
          flexShrink: 0,
        },
        name.replace(/ GO$/, '').slice(0, 50),
      ),
      ...(destination && nextDay
        ? [el('div', { fontSize: 22, color: muted }, day(trip.arrive))]
        : []),
    );

  const tree = el(
    'div',
    {
      width: '100%',
      height: '100%',
      flexDirection: 'column',
      background: ink,
      color: '#FFFFFF',
      fontFamily: 'Inter',
    },
    el(
      'div',
      {
        flexDirection: 'column',
        height: 474,
        padding: '56px 56px 40px',
        position: 'relative',
        alignItems: 'center',
      },
      el('div', {
        position: 'absolute',
        top: 0,
        bottom: 0,
        left: 0,
        width: 12,
        background: trip.color,
      }),
      el(
        'div',
        { alignItems: 'center', gap: 12, fontSize: 28, fontWeight: 600, color: muted },
        {
          type: 'img',
          props: {
            src: GO_LOGO_DATA_URL,
            width: 56,
            height: 28,
            style: { objectFit: 'contain' },
          },
        },
        'GO transit watch',
      ),
      el(
        'div',
        { color: muted, fontSize: 26, fontWeight: 500, marginTop: 36 },
        `${trip.lineName}${trip.trip ? ` · ${trip.trip}` : ''}`,
      ),
      el(
        'div',
        { width: '100%', justifyContent: 'space-between', marginTop: 48, gap: 24 },
        station(trip.from, trip.fromName, trip.depart, false),
        el(
          'div',
          {
            flexDirection: 'column',
            width: 208,
            alignItems: 'center',
            paddingTop: 10,
            gap: 20,
          },
          el(
            'div',
            { alignItems: 'center', gap: 10 },
            ...dots(),
            {
              type: 'img',
              props: {
                src: trip.mode === 'bus' ? bus : train,
                width: 36,
                height: 36,
              },
            },
            ...dots(),
          ),
          el(
            'div',
            { color: muted, fontSize: 24, fontWeight: 500 },
            `${Math.max(1, Math.round((trip.arrive - trip.depart) / 60))} min`,
          ),
        ),
        station(trip.to, trip.toName, trip.arrive, true),
      ),
      el(
        'div',
        { marginTop: 'auto', color: muted, fontSize: 24, fontWeight: 500 },
        `${day(trip.depart)} · Toronto time`,
      ),
    ),
    el(
      'div',
      {
        height: 156,
        padding: '0 56px',
        background: lime,
        color: ink,
        alignItems: 'center',
        justifyContent: 'space-between',
      },
      el(
        'div',
        { flexDirection: 'column', gap: 10 },
        el('div', { fontSize: 44, fontWeight: 700 }, 'Shared trip'),
        el('div', { fontSize: 26, fontWeight: 500 }, 'Open for departure updates'),
      ),
      { type: 'img', props: { src: arrow, width: 44, height: 44 } },
    ),
  );

  const fonts = await interFonts();
  return new ImageResponse(tree, { width: 1200, height: 630, fonts });
}
