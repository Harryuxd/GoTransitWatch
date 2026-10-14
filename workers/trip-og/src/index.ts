import { crawlerTripHtml } from './crawler-html';
import { isLinkPreviewCrawler } from './crawler';
import { ORIGIN, parseTrip } from './trip-share';
import { tripPreviewPng } from './trip-image';
import { loadTripLive } from './trip-live';

export interface Env {
  ORIGIN?: string;
  /** Static site origin to proxy human browsers to, e.g. https://gotrainwatch-web.pages.dev */
  PAGES_ORIGIN: string;
  METROLINX_API_KEY?: string;
}

const securityHeaders: Record<string, string> = {
  'X-Content-Type-Options': 'nosniff',
  'Referrer-Policy': 'no-referrer',
  'X-Robots-Tag': 'noindex, nofollow',
};

function origin(env: Env) {
  return env.ORIGIN?.replace(/\/$/, '') || ORIGIN;
}

function isPreviewPath(pathname: string) {
  return pathname === '/trip/preview-v3.png' || pathname === '/trip/preview-v2.png' || pathname === '/trip/preview.png';
}

async function proxySite(request: Request, env: Env): Promise<Response> {
  const incoming = new URL(request.url);
  const target = new URL(incoming.pathname + incoming.search, env.PAGES_ORIGIN);
  const headers = new Headers(request.headers);
  headers.set('Host', target.host);
  return fetch(target.toString(), {
    method: request.method,
    headers,
    redirect: 'follow',
  });
}

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    const url = new URL(request.url);
    const siteOrigin = origin(env);

    if (isPreviewPath(url.pathname)) {
      if (!['GET', 'HEAD'].includes(request.method)) {
        return new Response('Method Not Allowed', { status: 405 });
      }
      try {
        const trip = parseTrip(new URL(url.pathname + url.search, siteOrigin));
        const png = await tripPreviewPng(trip);
        const headers = new Headers(png.headers);
        headers.set(
          'Cache-Control',
          'public, max-age=86400, s-maxage=604800',
        );
        Object.entries(securityHeaders).forEach(([k, v]) => headers.set(k, v));
        if (request.method === 'HEAD') {
          return new Response(null, { status: 200, headers });
        }
        return new Response(png.body, { status: 200, headers });
      } catch {
        return new Response('Trip preview unavailable', {
          status: 400,
          headers: { 'Content-Type': 'text/plain; charset=utf-8', ...securityHeaders },
        });
      }
    }

    if (url.pathname === '/trip/live.json') {
      if (!['GET', 'HEAD'].includes(request.method)) {
        return new Response('Method Not Allowed', { status: 405 });
      }
      try {
        const trip = parseTrip(new URL('/trip' + url.search, siteOrigin));
        const payload = await loadTripLive(trip, env);
        const headers = new Headers({
          'Content-Type': 'application/json; charset=utf-8',
          'Cache-Control': 'public, max-age=30, s-maxage=30',
          ...securityHeaders,
        });
        if (request.method === 'HEAD') {
          return new Response(null, { status: 200, headers });
        }
        return new Response(JSON.stringify(payload), { status: 200, headers });
      } catch {
        return new Response(JSON.stringify({ error: 'Invalid trip link' }), {
          status: 400,
          headers: {
            'Content-Type': 'application/json; charset=utf-8',
            ...securityHeaders,
          },
        });
      }
    }

    // The /trip* route also receives the recipient page's script.
    if (url.pathname === '/trip/trip.js') {
      if (!['GET', 'HEAD'].includes(request.method)) {
        return new Response('Method Not Allowed', { status: 405 });
      }
      return proxySite(request, env);
    }

    if (url.pathname === '/trip' || url.pathname === '/trip/') {
      if (!['GET', 'HEAD'].includes(request.method)) {
        return new Response('Method Not Allowed', { status: 405 });
      }
      if (isLinkPreviewCrawler(request)) {
        try {
          const trip = parseTrip(new URL(url.pathname + url.search, siteOrigin));
          const html = crawlerTripHtml(trip, siteOrigin);
          const headers = new Headers({
            'Content-Type': 'text/html; charset=utf-8',
            'Cache-Control': 'public, max-age=300',
            ...securityHeaders,
          });
          if (request.method === 'HEAD') {
            return new Response(null, { status: 200, headers });
          }
          return new Response(html, { status: 200, headers });
        } catch {
          return new Response('Trip unavailable', {
            status: 400,
            headers: { 'Content-Type': 'text/plain; charset=utf-8', ...securityHeaders },
          });
        }
      }
      return proxySite(request, env);
    }

    return new Response('Not Found', { status: 404 });
  },
};
