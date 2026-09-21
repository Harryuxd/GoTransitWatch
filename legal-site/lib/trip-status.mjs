import { dateKey, time } from './trip-share.mjs';
const unavailable = { heading: 'Live departure updates are unavailable', detail: 'The times above were shared by the sender. Check station displays or GO Transit before travelling.' };
const normalize = value => String(value ?? '').replace(/^0+(?=\d)/, '');
function minutes(raw) {
  const match = String(raw ?? '').match(/^(?:\d{4}-\d{2}-\d{2}[ T])?(\d{2}):?(\d{2})(?::\d{2})?$/);
  if (!match || Number(match[1]) > 47 || Number(match[2]) > 59) return null;
  return Number(match[1]) * 60 + Number(match[2]);
}
function torontoMinutes(epoch) {
  const parts = new Intl.DateTimeFormat('en-GB', { timeZone: 'America/Toronto', hour: '2-digit', minute: '2-digit', hourCycle: 'h23' }).format(epoch * 1000);
  return minutes(parts);
}
export function departureStatus(trip, payload, now = Date.now() / 1000) {
  if (!trip.trip || dateKey(trip.depart) !== dateKey(now)) return unavailable;
  const source = payload?.NextService;
  if (source?.StopCode && source.StopCode !== trip.from) return unavailable;
  const services = (Array.isArray(source?.Lines) ? source.Lines : []).flatMap(line => (Array.isArray(line.Trips) ? line.Trips : [line]).map(item => ({ ...item, LineCode: line.LineCode })));
  const service = services.find(item => normalize(item.TripNumber) === normalize(trip.trip) && (!item.StopCode || item.StopCode === trip.from) && (!trip.line || item.LineCode === trip.line) && (() => {
    const raw = item.ScheduledDepartureTime ?? item.ScheduledTime;
    const serviceDay = String(raw ?? '').match(/^(\d{4}-\d{2}-\d{2})[ T]/)?.[1];
    if (serviceDay && serviceDay !== dateKey(trip.depart)) return false;
    const scheduled = minutes(raw);
    // Match date, service, line and boarding time. Trip numbers recur on other days.
    if (scheduled === null) return false;
    const delta = Math.abs(scheduled % 1440 - torontoMinutes(trip.depart));
    return Math.min(delta, 1440 - delta) <= 1;
  })());
  if (!service) return unavailable;
  if (['C', 'CANCELLED', 'CANCELED'].includes(String(service.Status).toUpperCase())) return { heading: 'This departure is cancelled', detail: 'Check GO Transit for another departure.', checkedAt: now };
  const scheduled = minutes(service.ScheduledDepartureTime ?? service.ScheduledTime);
  const computed = minutes(service.ComputedDepartureTime ?? service.EstimatedTime);
  let delay = computed === null ? null : computed - scheduled;
  if (delay !== null && delay < -720) delay += 1440;
  if (delay !== null && delay > 720) delay -= 1440;
  if (delay === null) return { heading: 'Departure found · estimate unavailable', detail: 'GO Transit has not supplied an updated departure time. Check station displays before boarding.', checkedAt: now };
  const departure = trip.depart + delay * 60;
  return { heading: delay > 0 ? `Departure delayed by ${delay} min` : 'No departure delay reported', detail: `Expected departure ${time(departure)} Toronto time. Check station displays before boarding.`, checkedAt: now };
}
export async function loadStatus(trip, { now = Date.now() / 1000, fetcher = fetch } = {}) {
  // Allow a late-running service to remain discoverable after its shared arrival time.
  if (now > trip.arrive + 6 * 3600 || dateKey(trip.depart) !== dateKey(now) || !trip.trip) return unavailable;
  const url = new URL(`https://api.openmetrolinx.com/OpenDataAPI/api/V1/Stop/NextService/${encodeURIComponent(trip.from)}`);
  url.searchParams.set('key', process.env.METROLINX_API_KEY?.trim() || '30027226');
  try {
    const response = await fetcher(url, { headers: { Accept: 'application/json' }, signal: AbortSignal.timeout(4000) });
    if (!response.ok) return unavailable;
    return departureStatus(trip, await response.json(), now);
  } catch { return unavailable; }
}
