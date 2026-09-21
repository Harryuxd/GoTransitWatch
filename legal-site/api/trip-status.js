import { parseTrip, origin, headers } from '../lib/trip-share.mjs';
import { loadStatus } from '../lib/trip-status.mjs';
export default async function handler(req, res) {
  headers(res, 'application/json; charset=utf-8');
  if (req.method !== 'GET') { res.statusCode = 405; res.setHeader('Allow', 'GET'); res.end('{}'); return; }
  try { const trip = parseTrip(new URL(req.url, origin)); res.end(JSON.stringify(await loadStatus(trip))); }
  catch { res.statusCode = 400; res.end(JSON.stringify({ error: 'Invalid trip link' })); }
}
