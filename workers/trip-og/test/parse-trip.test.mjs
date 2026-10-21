import assert from 'node:assert/strict';
import { parseTrip, title } from '../src/trip-share.ts';
import { crawlerTripHtml } from '../src/crawler-html.ts';

const depart = Math.floor(Date.parse('2026-09-22T17:15:00-04:00') / 1000);
const url = new URL(
  `/trip?v=1&from=UN&to=OA&depart=${depart}&arrive=${depart + 2520}&mode=train&trip=3817&line=LW`,
  'https://gotrainwatch.ca',
);
const trip = parseTrip(url);
assert.equal(trip.fromName, 'Union Station GO');
assert.match(title(trip), /Union/);
console.log('ok', title(trip));

assert.equal(trip.url.origin, 'https://gotransitwatch.ca');
const newDomainTrip = parseTrip(new URL(url.pathname + url.search, 'https://gotransitwatch.ca'));
assert.equal(newDomainTrip.url.href, trip.url.href);

const html = crawlerTripHtml(trip, 'https://gotransitwatch.ca');
assert.match(html, /property="og:url" content="https:\/\/gotransitwatch\.ca\/trip\?/);
assert.doesNotMatch(html, /https:\/\/gotrainwatch\.ca/);
assert.match(html, /GO transit watch/);
assert.match(html, /\/trip\/preview-v3\.png/);
assert.doesNotMatch(html, /Go train watch/i);
