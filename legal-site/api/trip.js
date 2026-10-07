import { parseTrip, origin, title, description, time, day, dateKey, escapeHTML as e, appURL, headers } from '../lib/trip-share.mjs';

export function renderTrip(trip, now = Date.now() / 1000) {
  const past = now > trip.arrive;
  const image = new URL('/trip/preview-v2.png', origin); image.search = trip.url.search;
  const arrivalDay = dateKey(trip.depart) === dateKey(trip.arrive) ? '' : `<span class="arrival-day">${e(day(trip.arrive))}</span>`;
  return `<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><meta name="robots" content="noindex,nofollow">
<title>${e(title(trip))} · GO transit watch</title><meta name="description" content="${e(description(trip))}">
<meta property="og:type" content="website"><meta property="og:site_name" content="GO transit watch"><meta property="og:title" content="${e(title(trip))}"><meta property="og:description" content="${e(description(trip))}"><meta property="og:url" content="${e(trip.url)}"><meta property="og:image" content="${e(image)}"><meta property="og:image:type" content="image/png"><meta property="og:image:width" content="1200"><meta property="og:image:height" content="630"><meta property="og:image:alt" content="${e(title(trip) + '. ' + description(trip))}"><meta name="twitter:card" content="summary_large_image"><meta name="twitter:image" content="${e(image)}">
<link rel="icon" href="/assets/app-icon.png"><link rel="stylesheet" href="/trip.css"><script src="/trip.js" defer></script></head>
<body><header><a class="brand" href="/"><img src="/assets/app-icon.png" alt="" width="40" height="40">GO transit watch</a><span class="header-note">A trip, shared with you</span></header>
<main style="--line:${trip.color}" data-status-url="/trip/status${e(trip.url.search)}" data-arrive="${trip.arrive}" data-past="${past}">
<div class="line-label"><span class="line-swatch" aria-hidden="true"></span>${e(trip.lineName)}${trip.trip ? ` <span class="service-number">· ${trip.mode === 'bus' ? 'Bus' : 'Train'} ${e(trip.trip)}</span>` : ''}</div>
<p class="date">${e(day(trip.depart))}</p>
<h1><span>${e(trip.fromName)}</span><span class="route-arrow" aria-label="to">↓</span><span>${e(trip.toName)}</span></h1>
<div class="times"><div><span class="label">Departure</span><strong>${e(time(trip.depart))}</strong></div><span class="time-arrow" aria-hidden="true">→</span><div><span class="label">Arrival</span><strong>${e(time(trip.arrive))}</strong>${arrivalDay}</div></div>
<p class="time-note">Times in Toronto · Trip details shared by the sender</p>
<section class="status" aria-labelledby="status-heading"><h2 id="status-heading" aria-live="polite">${past ? 'This trip’s arrival time has passed' : 'Checking departure updates…'}</h2><p id="status-detail">${past ? 'These are the shared trip times. Find another departure to plan your next trip.' : 'Shared times may change. Check station displays before boarding.'}</p><p id="status-updated"></p><button id="refresh" type="button"${past ? ' hidden' : ''}>Refresh status</button></section>
<div class="actions"><a class="primary" href="${e(appURL(trip, past))}">${past ? 'Find another departure in the app' : 'Open trip in GO transit watch'}<span aria-hidden="true"> ↗</span></a><a class="secondary" href="https://www.gotransit.com/en/plan-your-trip">Plan with GO Transit ↗</a></div>
<p class="privacy-note">This shares a train or bus service, never someone’s location.</p><noscript><p>Live updates need JavaScript. You can still view the shared times and open this trip in the app.</p></noscript>
</main><footer><a href="https://gotrainwatch.ca/">About GO transit watch</a><a href="https://gotrainwatch.ca/legal/privacy">Privacy</a><span>Independent app. Not affiliated with Metrolinx.</span></footer></body></html>`;
}
export default function handler(req, res) {
  headers(res, 'text/html; charset=utf-8');
  res.setHeader('Content-Security-Policy', "default-src 'none'; img-src 'self'; style-src 'self' 'unsafe-inline'; script-src 'self'; connect-src 'self'; base-uri 'none'; frame-ancestors 'none'; form-action 'none'");
  if (!['GET', 'HEAD'].includes(req.method)) { res.statusCode = 405; res.setHeader('Allow', 'GET, HEAD'); res.end(); return; }
  try { const trip = parseTrip(new URL(req.url, origin)); res.end(req.method === 'HEAD' ? undefined : renderTrip(trip)); }
  catch { res.statusCode = 400; res.end('<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><link rel="stylesheet" href="/trip.css"><title>Trip unavailable · GO transit watch</title><main><p class="brand">GO transit watch</p><h1>This trip link isn’t valid.</h1><p>Ask the sender to share the trip again.</p><a class="primary" href="/">Go to GO transit watch</a></main></html>'); }
}
