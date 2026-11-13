import {mountExternalHistory} from './external-history.js?v=20261112-1';
import { noticesForStation, stationServiceStatus } from './service-notices.js?v=20261112-1';
import { mountStationSearch } from './search-modal.js?v=20261110-qa1';
import { mountScrollEffects } from './scroll-effects.js?v=20261110-interactions1';
import { createLineBadge } from './app-chips.js?v=20261110-fa1';
import { stationPath } from './station-routes.js';
import { mountStationMap } from './apple-map.js?v=20261110-qa1';

const DEFAULT_API = 'https://go-tracker-live-activity.vercel.app/api/stations';
const params = new URLSearchParams(location.search);
const local = ['localhost', '127.0.0.1', '[::1]'].includes(location.hostname);
let api = DEFAULT_API;
if (local && params.get('api')) {
  try { const candidate = new URL(params.get('api'), location.origin); if (['http:', 'https:'].includes(candidate.protocol)) api = candidate.href; } catch { /* Keep the production source. */ }
}
const lines = {
  LW: { name: 'Lakeshore West', color: '#98002E' }, LE: { name: 'Lakeshore East', color: '#EE3124' },
  KI: { name: 'Kitchener', color: '#008652' }, MI: { name: 'Milton', color: '#F58220' },
  BR: { name: 'Barrie', color: '#003768' }, RH: { name: 'Richmond Hill', color: '#0097A9' },
  ST: { name: 'Stouffville', color: '#7C4D25' },
};
const $ = id => document.getElementById(id);
const refs = { rows: $('station-rows'), search: $('station-search'), filter: $('line-filter'), sort: $('sort-order'), dialog: $('station-detail'), freshness: $('freshness'), message: $('data-message') };
let snapshot = null;
let stations = [];
let period = 'live';
let selectedCode = '';
let map;
let request;
let detailRequest;
let hasError = false;
let initialStationHandled = false;

function node(tag, text, className) {
  const el = document.createElement(tag);
  if (text !== undefined && text !== null) el.textContent = text;
  if (className) el.className = className;
  return el;
}
function numeric(value) { return typeof value === 'number' && Number.isFinite(value) ? value : null; }
function formatTime(value, seconds = false) {
  const date = value ? new Date(value) : null;
  if (!date || !Number.isFinite(date.getTime())) return '—';
  return new Intl.DateTimeFormat('en-CA', { timeZone: 'America/Toronto', hour: 'numeric', minute: '2-digit', ...(seconds ? { second: '2-digit' } : {}) }).format(date);
}
function formatDate(value) {
  const date = new Date(value);
  return Number.isFinite(date.getTime()) ? new Intl.DateTimeFormat('en-CA', { timeZone: 'America/Toronto', month: 'short', day: 'numeric', year: 'numeric' }).format(date) : 'collection begins';
}
function liveIsStale() {
  const time = snapshot?.updatedAt ? new Date(snapshot.updatedAt).getTime() : NaN;
  return hasError || !Number.isFinite(time) || Date.now() - time > 180000 || Boolean(snapshot?.stale);
}
function stationMetrics(station) {
  if (period === 'live' && liveIsStale()) return { count: null, delayed: null, delay: null };
  const data = period === 'live' ? station.live : station.history;
  const count = numeric(period === 'live' ? data?.trains : data?.observedTrips);
  return { count, delayed: numeric(period === 'live' ? data?.delayed : data?.delayedTrips), delay: count > 0 ? numeric(period === 'live' ? data?.maxDelayMinutes : data?.averageDelayMinutes) : null };
}
function delayTone(value) { return value == null ? '' : value >= 10 ? 'red' : value >= 3 ? 'amber' : 'green'; }
function lineBadges(codes) {
  const group = node('div', null, 'line-badges');
  for (const code of Array.isArray(codes) ? codes : []) {
    const badge = createLineBadge(code);
    group.append(badge);
  }
  return group;
}
function matchingAlerts(station) {
  return noticesForStation(snapshot, station);
}
function filteredStations() {
  const query = '';
  return stations.filter(station => (!refs.filter.value || station.lines.includes(refs.filter.value)) && (!query || `${station.code} ${station.name} ${station.lines.map(code => lines[code]?.name || code).join(' ')}`.toLocaleLowerCase().includes(query))).sort((a, b) => {
    if (refs.sort.value === 'name') return a.name.localeCompare(b.name);
    const ma = stationMetrics(a), mb = stationMetrics(b);
    if (refs.sort.value === 'scheduled') return (numeric(b.today?.scheduled) ?? -1) - (numeric(a.today?.scheduled) ?? -1) || a.name.localeCompare(b.name);
    const delta = refs.sort.value === 'trips' ? (mb.count ?? -1) - (ma.count ?? -1) : (mb.delay ?? -1) - (ma.delay ?? -1);
    return delta || a.name.localeCompare(b.name);
  });
}
function renderRows(visible) {
  const fragment = document.createDocumentFragment();
  for (const station of visible) {
    const m = stationMetrics(station);
    const row = node('tr');
    if (station.code === selectedCode) row.classList.add('selected');
    const nameCell = node('td');
    const link = node('a', null, 'station-link');
    link.href = stationPath(station);
    link.setAttribute('aria-label', `${station.name}, view station details`);
    const service = stationServiceStatus(snapshot, station, new Date(), hasError);
    const dot = node('span', null, `status-dot ${service?.tone === 'suspended' ? 'red' : service ? 'amber' : m.count > 0 ? delayTone(m.delay) : ''}`);
    dot.setAttribute('aria-hidden', 'true');
    link.append(dot, node('span', station.code, 'station-code'), node('span', station.name.replace(/ GO$/, ''), 'station-name'));
    link.addEventListener('click', event => { if (!event.metaKey && !event.ctrlKey && !event.shiftKey && !event.altKey) { event.preventDefault(); openStation(station.code); } });
    nameCell.append(link);
    const lineCell = node('td'); lineCell.append(lineBadges(station.lines));
    const todayCell = node('td'), scheduled = numeric(station.today?.scheduled);
    if (scheduled == null) todayCell.append(node('span', '—', 'metric-value muted'));
    else {
      todayCell.append(node('span', `${(numeric(station.today.observed) ?? 0).toLocaleString()} seen`, 'metric-value'));
      todayCell.append(node('span', `of ${(numeric(station.today.scheduledSoFar) ?? 0).toLocaleString()} due · ${scheduled.toLocaleString()} today`, 'metric-description'));
    }
    const tripsCell = node('td'); tripsCell.append(node('span', m.count > 0 ? m.count.toLocaleString() : '—', `metric-value ${m.count > 0 ? '' : 'muted'}`));
    if (period === 'week' && m.count > 0) tripsCell.append(node('span', `${m.delayed ?? 0} delayed 3+ min`, 'metric-description'));
    const delayCell = node('td');
    const delayText = m.delay == null ? '—' : `${Math.round(m.delay)} min`;
    delayCell.append(node('span', delayText, `metric-value ${m.delay == null ? 'muted' : delayTone(m.delay)}`));
    delayCell.append(node('span', m.count > 0 ? (period === 'live' ? 'Highest reported' : 'Average reported') : 'No observations', 'metric-description'));
    const noticesCell = node('td');
    const alerts = matchingAlerts(station);
    const notice = node('span', alerts.length ? `${alerts.length} service notice${alerts.length === 1 ? '' : 's'}` : '—', `notice ${alerts.length ? '' : 'none'}`);
    if (alerts.length) notice.title = alerts.map(alert => alert.title).join('\n');
    if (service) {
      const status = node('a', service.title, `station-service-chip ${service.tone}`);
      status.href = `${stationPath(station)}#notices`;
      noticesCell.append(status);
    }
    noticesCell.append(notice);
    row.append(nameCell, lineCell, todayCell, tripsCell, delayCell, noticesCell);
    fragment.append(row);
  }
  refs.rows.replaceChildren(fragment);
}
function render() {
  const visible = filteredStations();
  renderRows(visible);
  $('empty-state').hidden = visible.length > 0 || !stations.length;
  $('results-count').textContent = `${visible.length} station${visible.length === 1 ? '' : 's'} across the network`;
  const observed = visible.filter(station => stationMetrics(station).count > 0);
  const hasCurrentData = snapshot && (period !== 'live' || !liveIsStale());
  $('summary-stations').textContent = hasCurrentData ? observed.length.toLocaleString() : '—';
  $('summary-trips').textContent = hasCurrentData ? observed.reduce((sum, station) => sum + (stationMetrics(station).count || 0), 0).toLocaleString() : '—';
  $('summary-delays').textContent = hasCurrentData ? observed.reduce((sum, station) => sum + (stationMetrics(station).delayed || 0), 0).toLocaleString() : '—';
  $('summary-trips-label').textContent = period === 'live' ? 'Stopped now' : 'Station-trip observations';
  $('summary-delays-label').textContent = period === 'live' ? 'Reporting a delay' : 'With a reported delay';
  $('trips-column').textContent = period === 'live' ? 'Stopped now' : 'Observed trips';
  refs.sort.querySelector('option[value="trips"]').textContent = period === 'live' ? 'Stopped now' : 'Observed trips';
  $('delay-column').textContent = period === 'live' ? 'Reported delay' : 'Average reported delay';
  $('coverage-note').textContent = period === 'live' ? '“Stopped now” is trains standing at a platform this minute. “Today” compares GO’s timetable with trains we saw.' : 'Unique trip observations at each station. Coverage is partial.';
  $('history-start').textContent = snapshot?.historyStartedAt ? `History collection began ${formatDate(snapshot.historyStartedAt)}.` : 'History begins when this dashboard first observes service.';
  if (map) {
    const mapStations = visible.map(station => period === 'week' ? { ...station, live: { trains: station.history?.observedTrips || 0, delayed: station.history?.delayedTrips || 0, maxDelayMinutes: station.history?.averageDelayMinutes ?? null } } : liveIsStale() ? { ...station, live: { trains: 0, delayed: 0, maxDelayMinutes: null, updatedAt: null } } : station);
    map.update(mapStations, { line: refs.filter.value, selectedCode });
  }
  renderFreshness();
}
function renderFreshness() {
  const time = snapshot?.updatedAt ? new Date(snapshot.updatedAt).getTime() : NaN;
  const stale = liveIsStale();
  refs.freshness.classList.toggle('fresh', !stale);
  refs.freshness.classList.toggle('stale', Boolean(stale));
  refs.freshness.lastElementChild.textContent = Number.isFinite(time) ? `${stale ? 'Last available' : 'Updated'} ${formatTime(snapshot.updatedAt, true)} · Toronto` : 'Live data unavailable';
  refs.message.hidden = !hasError && !snapshot?.stale;
  refs.message.firstElementChild.textContent = hasError ? 'Live data is temporarily unavailable. Showing the latest available station information.' : 'GO data is older than expected. These observations may have changed.';
}
async function fetchJson(url, signal) {
  const response = await fetch(url, { signal, headers: { Accept: 'application/json' }, cache: 'no-cache' });
  if (!response.ok) throw new Error(`HTTP ${response.status}`);
  return response.json();
}
async function load() {
  if (request) return;
  request = new AbortController();
  const controller = request;
  const timeout = setTimeout(() => controller.abort(), 20000);
  try {
    const data = await fetchJson(api, controller.signal);
    if (!Array.isArray(data.stations)) throw new Error('Invalid station response');
    snapshot = data;
    stations = data.stations.filter(station => station && typeof station.code === 'string' && typeof station.name === 'string').map(station => ({ ...station, lines: Array.isArray(station.lines) ? station.lines : [] }));
    hasError = false;
  } catch {
    hasError = true;
    if (!stations.length) {
      try { stations = (await fetchJson('./catalog.json')).map(station => ({ ...station, lines: Array.isArray(station.lines) ? station.lines : [] })); } catch { /* Error state remains visible. */ }
    }
  } finally {
    clearTimeout(timeout);
    request = null;
  }
  render();
  if (!initialStationHandled && stations.length) {
    initialStationHandled = true;
    const code = params.get('station')?.toUpperCase();
    if (code && stations.some(station => station.code === code)) openStation(code);
  }
}
function renderDetailStatistics(station) {
  const m = stationMetrics(station);
  const observations = node('div'); observations.append(node('strong', m.count > 0 ? String(m.count) : '—'), node('span', period === 'live' ? 'Trains observed here' : 'Observed trips · 7 days'));
  const delays = node('div'); delays.append(node('strong', m.count > 0 ? String(m.delayed ?? 0) : '—'), node('span', 'Reported delays · 3+ min'));
  const average = node('div'); average.append(node('strong', m.delay != null ? `${Math.round(m.delay)} min` : '—'), node('span', period === 'live' ? 'Highest reported delay' : 'Average reported delay'));
  $('detail-statistics').replaceChildren(observations, delays, average);
}
function detailState(text) { $('detail-departures').replaceChildren(node('p', text, 'detail-state')); }
function openStation(code) {
  const station = stations.find(value => value.code === code);
  if (station) location.assign(stationPath(station));
}

function closeStation() { refs.dialog.close(); }
refs.dialog.addEventListener('close', () => {
  detailRequest?.abort(); detailRequest = null; selectedCode = '';
  const url = new URL(location.href); url.searchParams.delete('station'); history.replaceState(null, '', url); render();
});
$('close-detail').addEventListener('click', closeStation);
refs.dialog.addEventListener('click', event => { if (event.target === refs.dialog) { const r = refs.dialog.getBoundingClientRect(); if (event.clientX < r.left || event.clientX > r.right || event.clientY < r.top || event.clientY > r.bottom) closeStation(); } });
refs.filter.addEventListener('change', render);
refs.sort.addEventListener('change', render);
for (const button of document.querySelectorAll('[data-period]')) button.addEventListener('click', () => { period = button.dataset.period; for (const item of document.querySelectorAll('[data-period]')) item.setAttribute('aria-pressed', String(item === button)); render(); });
$('retry').addEventListener('click', load);
document.addEventListener('visibilitychange', () => { if (!document.hidden) load(); });
map = mountStationMap($('station-map'), [], { onSelect: code => openStation(typeof code === 'string' ? code : code.code) });
load();
setInterval(() => { if (!document.hidden) load(); }, 60000);
setInterval(() => { if (!document.hidden) render(); }, 15000);

let searchController;
const scrollController=mountScrollEffects();
fetchJson('./catalog.json').then(values=>{searchController=mountStationSearch(refs.search,values);}).catch(()=>{searchController=mountStationSearch(refs.search,stations);});
window.addEventListener('pagehide',event=>{if(!event.persisted){searchController?.destroy();scrollController.destroy();}});

const externalHistory = mountExternalHistory($('external-history'));
refs.filter.addEventListener('change',()=>externalHistory.setLine(refs.filter.value));
