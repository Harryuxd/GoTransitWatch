import type { Trip } from './trip-share';
import { description, escapeHTML, title } from './trip-share';

/** Minimal HTML for link-preview crawlers (iMessage, WhatsApp, Slack, …). */
export function crawlerTripHtml(trip: Trip, origin: string): string {
  // A still of the og:video, so clients that don't play video show the same art.
  const image = new URL('/assets/og-trip-share.png', origin);
  const video = new URL('/assets/og-train-v2.mp4', origin);
  const t = escapeHTML(title(trip));
  const d = escapeHTML(description(trip));
  const u = escapeHTML(trip.url.href);
  const img = escapeHTML(image.href);
  const vid = escapeHTML(video.href);
  const alt = escapeHTML(`${title(trip)}. ${description(trip)}`);
  return `<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><meta name="robots" content="noindex,nofollow">
<title>${t} · GO transit watch</title><meta name="description" content="${d}">
<meta property="og:type" content="website"><meta property="og:site_name" content="GO transit watch"><meta property="og:title" content="${t}"><meta property="og:description" content="${d}"><meta property="og:url" content="${u}"><meta property="og:image" content="${img}"><meta property="og:image:type" content="image/png"><meta property="og:image:width" content="1280"><meta property="og:image:height" content="720"><meta property="og:image:alt" content="${alt}"><meta name="twitter:card" content="summary_large_image"><meta name="twitter:title" content="${t}"><meta name="twitter:description" content="${d}"><meta name="twitter:image" content="${img}">
<meta property="og:video" content="${vid}"><meta property="og:video:secure_url" content="${vid}"><meta property="og:video:type" content="video/mp4"><meta property="og:video:width" content="1280"><meta property="og:video:height" content="720">
</head><body><p>${t}</p><p><a href="${u}">Open trip</a></p></body></html>`;
}
