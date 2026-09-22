import { test } from 'node:test';
import assert from 'node:assert/strict';
import { parseTrip, origin, appURL } from '../lib/trip-share.mjs';
import { renderTrip } from '../api/trip.js';
import { tripImage } from '../api/trip-image.js';
import { departureStatus, loadStatus } from '../lib/trip-status.mjs';
const depart = Date.parse('2026-09-21T17:15:00-04:00') / 1000;
const link = (overrides = {}) => {
  const url = new URL('/trip', origin);
  url.search = new URLSearchParams({ v: '1', from: 'UN', to: 'OA', depart: String(depart), arrive: String(depart + 2520), mode: 'train', trip: '1234', line: 'LW', ...overrides });
  return url;
};
test('canonical station names, server-rendered preview and app links retain exact service', () => {
  const trip = parseTrip(link({ fromName: 'Spoofed name' }));
  assert.equal(trip.fromName, 'Union Station GO');
  const html = renderTrip(trip, depart - 60);
  assert.match(html, /property="og:image"/);
  assert.match(html, /image\/png/);
  assert.match(html, /5:15/);
  assert.match(html, /Checking departure updates/);
  const app = new URL(appURL(trip));
  assert.equal(app.host, 'shared-trip');
  assert.equal(app.searchParams.get('trip'), '1234');
  assert.equal(app.searchParams.get('depart'), String(depart));
  assert.equal(app.searchParams.has('platform'), false);
  assert.equal(new URL(appURL(trip, true)).host, 'route');
});
test('rejects invalid dates, duplicate parameters, unsupported versions and malformed IDs', () => {
  for (const overrides of [{v:'2'}, {depart:'NaN'}, {depart:'Infinity'}, {arrive:String(depart - 1)}, {arrive:String(depart + 90000)}, {from:'../UN'}, {to:'UN'}, {mode:'plane'}, {trip:'<script>'}]) assert.throws(() => parseTrip(link(overrides)));
  const duplicate = link(); duplicate.searchParams.append('from', 'XX'); assert.throws(() => parseTrip(duplicate));
});
test('untrusted names are escaped in HTML, metadata and data attributes', () => {
  const html = renderTrip(parseTrip(link({ from:'999', fromName:'<script>alert("x")</script>' })), depart - 60);
  assert.ok(!html.includes('<script>alert'));
  assert.match(html, /&lt;script&gt;/);
});
test('past trip page gives route recovery and does not claim actual arrival', () => {
  const html = renderTrip(parseTrip(link()), depart + 9000);
  assert.match(html, /arrival time has passed/);
  assert.match(html, /Find another departure/);
  assert.doesNotMatch(html, /This train has arrived/);
});
test('overnight arrival retains its calendar date', () => {
  const start = Date.parse('2026-09-21T23:45:00-04:00') / 1000;
  const html = renderTrip(parseTrip(link({ depart:String(start), arrive:String(start + 3600) })), start - 60);
  assert.match(html, /arrival-day/);
  assert.match(html, /Sep 22/);
});
const feed = (fields = {}) => ({ NextService: { StopCode: 'UN', Lines: [{ LineCode:'LW', TripNumber:'001234', ScheduledDepartureTime:'1715', ComputedDepartureTime:'1722', ...fields }] } });
test('live match requires service, day, line and departure time', () => {
  const trip = parseTrip(link());
  assert.match(departureStatus(trip, feed(), depart - 60).heading, /7 min/);
  for (const f of [feed({TripNumber:'9999'}), feed({LineCode:'KI'}), feed({ScheduledDepartureTime:'1815'})]) assert.match(departureStatus(trip, f, depart - 60).heading, /unavailable/);
  assert.match(departureStatus(trip, feed(), depart - 86400).heading, /unavailable/);
  assert.match(departureStatus(trip, feed({Status:'C'}), depart - 60).heading, /cancelled/);
  assert.match(departureStatus(trip, feed({ComputedDepartureTime:undefined}), depart - 60).heading, /estimate unavailable/);
});
test('nested feed format and upstream failures degrade honestly', async () => {
  const trip = parseTrip(link());
  const nested = {NextService:{Lines:[{LineCode:'LW',Trips:[{TripNumber:'1234',ScheduledTime:'17:15',EstimatedTime:'17:20'}]}]}};
  assert.match(departureStatus(trip, nested, depart - 60).heading, /5 min/);
  assert.match((await loadStatus(trip, {now:depart-60, fetcher:async () => {throw Error('offline');}})).heading, /unavailable/);
});
test('preview is a real 1200 × 630 PNG', async () => {
  const response = tripImage(parseTrip(link()));
  const png = Buffer.from(await response.arrayBuffer());
  assert.equal(png.subarray(1,4).toString(), 'PNG');
  assert.equal(png.readUInt32BE(16),1200);
  assert.equal(png.readUInt32BE(20),630);
});

test('production feed timestamps preserve the service date', () => {
  const trip = parseTrip(link());
  const production = feed({ScheduledDepartureTime:'2026-09-21 17:15:00', ComputedDepartureTime:'2026-09-21 17:22:00', StopCode:'UN'});
  assert.match(departureStatus(trip, production, depart - 60).heading, /7 min/);
  const otherDay = feed({ScheduledDepartureTime:'2026-09-20 17:15:00', ComputedDepartureTime:'2026-09-20 17:22:00'});
  assert.match(departureStatus(trip, otherDay, depart - 60).heading, /unavailable/);
});
