import {mountExternalHistory} from '/stations/external-history.js?v=20261112-1';
import { noticesForStation, stationServiceStatus } from '/stations/service-notices.js?v=20261112-1';
import { mountStationSearch } from '/stations/search-modal.js?v=20261110-qa1';
import { mountStationWeather } from '/stations/station-weather.js?v=20261110-interactions1';
import { mountScrollEffects } from '/stations/scroll-effects.js?v=20261110-interactions1';
import { createLineBadge, createPlatformChip } from '/stations/app-chips.js?v=20261110-fa1';
import { mountStationMap } from '/stations/apple-map.js?v=20261110-qa1';
import { stationPath } from '/stations/station-routes.js';

const API = 'https://go-tracker-live-activity.vercel.app/api/stations';
const code = (document.body.dataset.stationCode || new URLSearchParams(location.search).get('code') || '').toUpperCase();
const $ = id => document.getElementById(id);
const externalHistory = mountExternalHistory($('external-history'),{code});
const lineNames = { LW: 'Lakeshore West', LE: 'Lakeshore East', KI: 'Kitchener', MI: 'Milton', BR: 'Barrie', RH: 'Richmond Hill', ST: 'Stouffville' };
const lineColors = { LW: '#98002E', LE: '#EE3124', KI: '#008652', MI: '#F58220', BR: '#003768', RH: '#0097A9', ST: '#7C4D25' };
let catalog = [];
let station;
let snapshot;
let request;
let map;
let failed = false;
let expandedNotices = false;
let stopped = false;
let shareTimer;
let searchController;
let weatherController;
const scrollController=mountScrollEffects();

function element(tag, text, className) {
  const node = document.createElement(tag);
  if (text !== undefined && text !== null) node.textContent = String(text);
  if (className) node.className = className;
  return node;
}
function text(id, value) { const target = id === 'detail-error' ? $(id)?.querySelector('span') || $(id) : $(id); if (target) target.textContent = value; }
function number(value) { return typeof value === 'number' && Number.isFinite(value) ? value : null; }
function count(value) { return number(value) !== null && value >= 0 ? value.toLocaleString('en-CA') : '—'; }
function minutes(value) { return number(value) !== null && value >= 0 ? `${Number(value.toFixed(1))} min` : '—'; }
function validDate(value) { const date = value ? new Date(value) : null; return date && Number.isFinite(date.getTime()) ? date : null; }
function time(value, seconds = false) {
  const date = validDate(value);
  return date ? new Intl.DateTimeFormat('en-CA', { timeZone: 'America/Toronto', hour: 'numeric', minute: '2-digit', ...(seconds ? { second: '2-digit' } : {}) }).format(date) : '—';
}
function dateLabel(value) {
  const date = validDate(value);
  return date ? new Intl.DateTimeFormat('en-CA', { timeZone: 'America/Toronto', month: 'short', day: 'numeric', year: 'numeric' }).format(date) : 'collection begins';
}
function sourceIsStale() {
  const date = validDate(snapshot?.updatedAt);
  return failed || !date || Boolean(snapshot?.stale) || Date.now() - date.getTime() > 180000;
}
function stationNotices() {
  return noticesForStation(snapshot, station);
}

function renderHeader() {
  if (!station) return;
  text('station-code', station.code);
  text('station-name', station.name.replace(/ GO$/, ''));
  const badges = document.createDocumentFragment();
  for (const line of station.lines || []) {
    const badge = createLineBadge(line);
    badges.append(badge);
  }
  $('station-lines')?.replaceChildren(badges);
  text('about-title', station.name);
  const aboutLines = document.createDocumentFragment();
  for (const line of station.lines || []) {
    const item = element('span', null, 'detail-about-line');
    item.append(createLineBadge(line), element('span', lineNames[line] || line));
    aboutLines.append(item);
  }
  $('station-location-info')?.replaceChildren(aboutLines);
}
function renderLive() {
  const stale = sourceIsStale();
  const live = station?.live;
  const observed = !stale && number(live?.trains) > 0;
  text('live-trains', observed ? count(live.trains) : '—');
  text('live-delayed', observed ? count(live.delayed) : '—');
  text('live-max-delay', observed ? minutes(live.maxDelayMinutes) : '—');
  const today = station?.today;
  const scheduled = number(today?.scheduled);
  text('today-scheduled', Number.isFinite(scheduled) ? count(scheduled) : '—');
  if (!Number.isFinite(scheduled)) text('today-summary', snapshot ? 'GO’s timetable for today isn’t available yet.' : 'Checking GO’s timetable for today.');
  else if (scheduled === 0) text('today-summary', 'No trains are scheduled to stop here today.');
  else {
    const due = Math.max(0, number(today.scheduledSoFar) || 0), seen = Math.max(0, number(today.observed) || 0);
    text('today-summary', `${count(scheduled)} train${scheduled === 1 ? '' : 's'} scheduled today, ${count(due)} due by now. We saw ${count(seen)} stopped here; we don’t catch every train.`);
  }
  const notices = stationNotices();
  text('notice-count', String(notices.length));
  text('notice-summary', notices.length ? `${notices.length} relevant service notice${notices.length === 1 ? '' : 's'}, including any planned works.` : 'No matching notices were returned by the feed.');
  const sourceDate = validDate(snapshot?.updatedAt);
  text('source-status', sourceDate ? `${stale ? 'Last available' : 'Updated'} ${time(snapshot.updatedAt, true)} · Toronto` : 'Waiting for live observations');
  $('source-status')?.classList.toggle('is-stale', stale);
  text('source-summary', sourceDate ? `Metrolinx feed ${stale ? 'last available' : 'updated'} at ${time(snapshot.updatedAt)}` : 'Live feed freshness is not yet available.');
  const service = stationServiceStatus(snapshot, station, new Date(), failed);
  const banner = $('service-impact');
  if (banner) {
    banner.hidden = !service;
    banner.className = `station-service-banner ${service?.tone || ''}`;
    text('service-impact-title', service?.title || '');
    text('service-impact-copy', service?.detail || '');
  }
  if (!snapshot) {
    text('live-status-title', failed ? 'Live data unavailable' : 'Checking station status');
    text('live-status-copy', 'Station information remains available while we check GO’s public feed.');
  } else if (stale) {
    text('live-status-title', 'Live observations unavailable');
    text('live-status-copy', 'The latest station snapshot is older than expected. Historical observations remain available.');
  } else if (!observed) {
    text('live-status-title', 'No live station observations');
    text('live-status-copy', 'No train is currently reported stopped here in the latest sample. This does not mean service is on time or cancelled.');
  } else if (number(live.maxDelayMinutes) >= 3) {
    text('live-status-title', `${minutes(live.maxDelayMinutes)} reported delay`);
    text('live-status-copy', `${count(live.trains)} train${live.trains === 1 ? '' : 's'} observed at this station. GO’s trip-level delay is shown; it is not a measured station arrival delay.`);
  } else {
    text('live-status-title', 'Train observed at station');
    text('live-status-copy', 'The latest stopped-train sample has no reported delay of 3 minutes or more. Coverage is partial.');
  }
  text('live-observation-note', observed ? 'Based on trains GO reported stopped here in the last few minutes. A train counts as delayed when GO reports it 3 or more minutes late.' : 'No recent stopped-train sample. Missing data means unknown, not on time.');
  if (map && station) map.update([{ ...station, live: observed ? live : { trains: 0, delayed: 0, maxDelayMinutes: null } }], { selectedCode: code });
}
function renderHistory() {
  const history = station?.history;
  const observed = number(history?.observedTrips) || 0;
  const delayed = Math.min(observed, Math.max(0, number(history?.delayedTrips) || 0));
  text('history-trips', observed > 0 ? count(observed) : '—');
  text('history-delayed', observed > 0 ? count(delayed) : '—');
  text('history-average', observed > 0 ? minutes(history?.averageDelayMinutes) : '—');
  text('history-start-date', snapshot?.historyStartedAt ? dateLabel(snapshot.historyStartedAt) : 'Not started yet');
  text('history-start', snapshot?.historyStartedAt ? 'The seven-day view fills in as observations accumulate.' : 'History begins when this dashboard first collects station observations.');
  const breakdown = document.createDocumentFragment();
  if (observed > 0) {
    const track = element('div', null, 'detail-breakdown-track');
    track.setAttribute('role', 'img');
    track.setAttribute('aria-label', `${delayed} of ${observed} observed trips had a reported delay of at least 3 minutes.`);
    const delayedPart = element('span', null, 'detail-breakdown-delayed');
    delayedPart.style.width = `${delayed / observed * 100}%`;
    track.append(delayedPart);
    breakdown.append(track, element('p', `${delayed} of ${observed} observed trips reported a delay of 3+ minutes. This is not an official on-time rate.`));
  } else breakdown.append(element('p', 'No station history yet. We do not estimate past performance from missing data.', 'detail-empty'));
  $('history-breakdown')?.replaceChildren(breakdown);
  const rows = (Array.isArray(snapshot?.historyDaily) ? snapshot.historyDaily : []).filter(row => /^\d{4}-\d{2}-\d{2}$/.test(row?.day)).slice(-7);
  const graph = document.createDocumentFragment();
  const maximum = Math.max(1, ...rows.map(row => Math.max(0, number(row.observedTrips) || 0)));
  for (const day of rows) {
    const trips = Math.max(0, number(day.observedTrips) || 0);
    const late = Math.min(trips, Math.max(0, number(day.delayedTrips) || 0));
    const label = new Intl.DateTimeFormat('en-CA', { timeZone: 'America/Toronto', month: 'short', day: 'numeric' }).format(new Date(`${day.day}T12:00:00Z`));
    const item = element('div', null, 'detail-day');
    item.setAttribute('role', 'listitem');
    item.setAttribute('aria-label', trips ? `${label}: ${trips} observed trips, ${late} with a reported delay of 3 minutes or more` : `${label}: no observations`);
    item.title = item.getAttribute('aria-label');
    const bars = element('div', null, 'detail-day-bars');
    const total = element('span', null, 'detail-day-observed');
    const delays = element('span', null, 'detail-day-delayed');
    total.style.height = `${trips / maximum * 100}%`;
    delays.style.height = `${late / maximum * 100}%`;
    if (!trips) item.classList.add('is-empty');
    bars.append(total, delays);
    item.append(bars, element('small', label));
    graph.append(item);
  }
  if (!rows.length) graph.append(element('p', 'Daily observations will appear here as collection grows.', 'detail-empty'));
  $('history-chart')?.setAttribute('role', 'list');
  $('history-chart')?.replaceChildren(graph);
  text('history-chart-note', 'Seven service days · observed trips and trips reporting 3+ min delay. Each trip contributes its highest sampled delay; coverage is partial.');
}
function renderNotices() {
  const notices = stationNotices();
  const fragment = document.createDocumentFragment();
  for (const notice of notices.slice(0, expandedNotices ? notices.length : 3)) {
    const card = element('article', null, 'detail-notice');
    card.append(element('span', notice.label, `station-service-chip ${notice.closure ? 'suspension-notice' : 'maintenance'}`), element('h3', notice.title), element('p', notice.detail || 'Check GO Transit for the latest information.'));
    fragment.append(card);
  }
  if (!notices.length) fragment.append(element('p', snapshot ? 'No matching service notices were returned by GO’s feed. Check station displays and announcements for your journey.' : 'Checking service notices…', 'detail-empty'));
  $('notice-list')?.replaceChildren(fragment);
  if ($('more-notices')) {
    $('more-notices').hidden = notices.length <= 3;
    $('more-notices').textContent = expandedNotices ? 'Show fewer notices' : `Show all ${notices.length} notices`;
    $('more-notices').setAttribute('aria-expanded', String(expandedNotices));
  }
}
function renderDepartures() {
  externalHistory.setDepartures(snapshot?.departures);
  const updated = validDate(snapshot?.departuresUpdatedAt);
  const stale = failed || !updated || Date.now() - updated.getTime() > 180000;
  text('departure-updated', updated ? `${stale ? 'Last available' : 'Updated'} ${time(snapshot.departuresUpdatedAt)} · Toronto time${stale ? ' · Predictions may have changed' : ''}` : 'Departure source time unavailable · Toronto time');
  const departures = Array.isArray(snapshot?.departures) ? snapshot.departures : [];
  const fragment = document.createDocumentFragment();
  for (const departure of departures) {
    const row = element('div', null, 'detail-departure');
    const times = element('div', null, 'detail-departure-times');
    const scheduled = departure.scheduledAt;
    const expected = departure.expectedAt;
    if (scheduled && expected && time(scheduled) !== time(expected)) {
      times.append(element('del', time(scheduled)), element('strong', time(expected)));
    } else times.append(element('strong', time(expected || scheduled)));
    const route = element('div', null, 'detail-departure-route');
    const destination = typeof departure.destination === 'string' ? departure.destination.replace(/^[A-Z]{1,3}\s*[-–]\s*/, '') : 'GO train';
    route.append(element('strong', destination));
    const metadata = element('div', null, 'detail-departure-metadata');
    if (departure.lineCode) metadata.append(createLineBadge(departure.lineCode));
    metadata.append(element('small', [departure.tripNumber ? `Trip ${departure.tripNumber}` : '', departure.status].filter(Boolean).join(' · ')));
    route.append(metadata);
    const platform = element('div', null, 'detail-departure-platform');
    platform.append(createPlatformChip(departure.platform, departure.platformConfirmed));
    platform.append(element('small', departure.platform ? departure.platformConfirmed ? 'Assigned' : 'Scheduled' : 'Platform pending'));
    if (departure.status === 'Cancelled') row.classList.add('is-cancelled');
    if (stale) row.classList.add('is-stale');
    row.append(times, route, platform);
    fragment.append(row);
  }
  $('departure-board')?.replaceChildren(fragment);
  const empty = $('departures-empty');
  if (empty) {
    empty.hidden = departures.length > 0;
    empty.textContent = snapshot?.departuresError || (!snapshot && !failed ? 'Loading upcoming departures…' : failed ? 'The departure board is temporarily unavailable. Try again shortly.' : 'No upcoming departures were returned by GO’s feed. This does not confirm service is cancelled.');
  }
}
function render() {
  renderHeader(); renderLive(); renderHistory(); renderNotices(); renderDepartures();
}
async function fetchJSON(url, signal) {
  const response = await fetch(url, { headers: { Accept: 'application/json' }, cache: 'no-cache', signal });
  if (!response.ok) throw new Error(`HTTP ${response.status}`);
  return response.json();
}
async function refresh() {
  if (stopped || request || !station || document.hidden) return;
  const controller = new AbortController(); request = controller;
  const timeout = setTimeout(() => controller.abort(), 15000);
  $('source-status')?.classList.add('is-loading');
  try {
    const endpoint = new URL(API); endpoint.searchParams.set('code', code);
    const data = await fetchJSON(endpoint, controller.signal);
    const liveStation = Array.isArray(data.stations) ? data.stations.find(value => value.code === code) : null;
    if (!liveStation) throw new Error('Station not present in response');
    snapshot = data; station = { ...station, ...liveStation, lines: Array.isArray(liveStation.lines) ? liveStation.lines : station.lines };
    failed = false;
    if ($('detail-error')) $('detail-error').hidden = true;
  } catch {
    if (!stopped) {
      failed = true;
      text('detail-error', 'Live data is temporarily unavailable. The last available information is shown below.');
      if ($('detail-error')) $('detail-error').hidden = false;
    }
  } finally {
    clearTimeout(timeout); if (request === controller) request = null;
    $('source-status')?.classList.remove('is-loading');
    if (!stopped) render();
  }
}
function clock() { text('station-clock', `${time(new Date().toISOString())} · Toronto time`); }
async function share() {
  const button = $('share-station');
  const url = station ? new URL(stationPath(station), location.origin).href : location.href;
  const title = station ? `${station.name} · GO transit watch` : document.title;
  try {
    if (navigator.share) await navigator.share({ title, url });
    else { await navigator.clipboard.writeText(url); if (button) button.textContent = 'Link copied'; }
  } catch (error) {
    if (error?.name !== 'AbortError' && button) button.textContent = 'Copy link unavailable';
  }
  clearTimeout(shareTimer);
  shareTimer = setTimeout(() => { if (button) button.textContent = 'Share'; }, 2200);
}
$('more-notices')?.addEventListener('click', () => { expandedNotices = !expandedNotices; renderNotices(); });
$('retry-detail')?.addEventListener('click', refresh);
$('share-station')?.addEventListener('click', share);
document.querySelectorAll('.detail-tabs a').forEach(link => link.addEventListener('click', () => {
  document.querySelectorAll('.detail-tabs a').forEach(item => { item.classList.toggle('is-active', item === link); item.classList.toggle('active', item === link); if (item === link) item.setAttribute('aria-current', 'location'); else item.removeAttribute('aria-current'); });
}));
document.addEventListener('visibilitychange', () => { if (!document.hidden) { clock(); refresh(); } });
const refreshTimer = setInterval(refresh, 60000);
const freshnessTimer = setInterval(() => { if (!document.hidden && !stopped) renderLive(); }, 15000);
const clockTimer = setInterval(clock, 60000);
window.addEventListener('pagehide', event => {
  if (event.persisted) return;
  stopped = true; request?.abort(); map?.destroy();
  searchController?.destroy(); weatherController?.destroy(); scrollController.destroy();
  clearInterval(refreshTimer); clearInterval(freshnessTimer); clearInterval(clockTimer); clearTimeout(shareTimer);
});
clock();
(async () => {
  try {
    const values = await fetchJSON('/stations/catalog.json', AbortSignal.timeout(10000));
    catalog = Array.isArray(values) ? values.filter(value => value && typeof value.code === 'string' && typeof value.name === 'string') : [];
    station = catalog.find(value => value.code === code);
    if (!station) throw new Error('Unknown station');
    renderHeader(); render();
    searchController=mountStationSearch($('station-search'),catalog);
    weatherController=mountStationWeather({code,header:$('station-heading-weather'),card:$('weather')});
    if ($('detail-map')) map = mountStationMap($('detail-map'), [station], { detail: true, onSelect: selectedCode => { const selected = catalog.find(value => value.code === selectedCode); if (selected && selected.code !== code) location.assign(stationPath(selected)); } });
    await refresh();
  } catch {
    failed = true;
    text('detail-error', 'This station could not be loaded. Return to all stations and choose a station to continue.');
    if ($('detail-error')) $('detail-error').hidden = false;
    text('source-status', 'Station information unavailable');
    text('live-status-title', 'Station unavailable');
    text('live-status-copy', 'Choose a station from the directory to view current information.');
    text('departures-empty', 'Station details are unavailable.');
  }
})();

