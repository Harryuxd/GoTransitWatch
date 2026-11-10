import { mountSchematicMap, LINES } from './station-map.js?v=20261110-qa1';

const TOKEN_ENDPOINT = 'https://go-tracker-live-activity.vercel.app/api/maps-token';
let framework;

/** Use Apple's hosted framework; obtain renewed origin-bound tokens without exposing a private key. */
function loadAppleMaps() {
  if (framework) return framework;
  framework = new Promise((resolve, reject) => {
    const script = document.createElement('script');
    script.src = 'https://cdn.apple-mapkit.com/mk/5.79.x/mapkit.js';
    script.crossOrigin = 'anonymous';
    script.async = true;
    const timer = setTimeout(() => reject(new Error('Map framework timed out')), 20000);
    script.onerror = () => { clearTimeout(timer); reject(new Error('Map framework unavailable')); };
    script.onload = () => {
      const sdk = window.mapkit;
      if (!sdk) { clearTimeout(timer); reject(new Error('Map framework unavailable')); return; }
      const initialized = event => {
        if (event.status !== 'Initialized') return;
        clearTimeout(timer);
        sdk.removeEventListener('configuration-change', initialized);
        sdk.removeEventListener('error', failed);
        resolve(sdk);
      };
      const failed = () => { clearTimeout(timer); reject(new Error('Map authorization unavailable')); };
      sdk.addEventListener('configuration-change', initialized);
      sdk.addEventListener('error', failed);
      sdk.init({
        language: 'en',
        authorizationCallback: done => {
          fetch(TOKEN_ENDPOINT, { cache: 'no-store', signal: AbortSignal.timeout(12000) })
            .then(response => { if (!response.ok) throw new Error('Map authorization unavailable'); return response.json(); })
            .then(({ token }) => done(token)).catch(failed);
        },
      });
    };
    document.head.append(script);
  });
  return framework;
}

function pin(station, selectedCode, onSelect) {
  const delay = station.live?.maxDelayMinutes;
  const observed = station.live?.trains > 0 && Number.isFinite(delay);
  const status = !observed ? 'unknown' : delay >= 10 ? 'disrupted' : delay >= 3 ? 'delayed' : 'observed';
  const button = document.createElement('button');
  button.type = 'button';
  button.className = `station-map__apple-pin station-map__apple-pin--${status}`;
  button.classList.toggle('is-selected', station.code === selectedCode);
  const detail = observed ? `${delay} minute reported delay` : 'No recent observations';
  button.title = `${station.name} · ${detail}`;
  button.setAttribute('aria-label', `${station.name}: ${detail}`);
  button.setAttribute('aria-pressed', String(station.code === selectedCode));
  const dot = document.createElement('span'); dot.className = 'station-map__dot';
  const label = document.createElement('span'); label.className = 'station-map__apple-code'; label.textContent = station.code;
  button.append(dot, label);
  button.addEventListener('click', event => { event.stopPropagation(); onSelect(station.code); });
  return button;
}

/** Keep the station overview usable if Apple Maps is blocked or temporarily unavailable. */
export function mountStationMap(container, stations, { onSelect = () => {}, detail = false } = {}) {
  let current = stations;
  const catalog = new Map(stations.map(station => [station.code, station]));
  let options = {};
  let fallback = mountSchematicMap(container, stations, { onSelect });
  let map;
  let sdk;
  let annotations = [];
  let overlays = [];
  let fitKey = '';
  let destroyed = false;
  let root;

  function render() {
    if (!map || !sdk || destroyed) return;
    const visible = current.filter(station => Number.isFinite(station.lat) && Number.isFinite(station.lng));
    const nextAnnotations = visible.map(station => new sdk.Annotation(
      new sdk.Coordinate(station.lat, station.lng),
      () => pin(station, options.selectedCode, onSelect),
      { title: station.name, calloutEnabled: false, animates: false,
        displayPriority: station.code === options.selectedCode ? 1000 : station.code === 'UN' ? 950 : station.live?.maxDelayMinutes >= 3 ? 900 : 500 },
    ));
    map.removeAnnotations(annotations);
    annotations = nextAnnotations;
    map.addAnnotations(annotations);
    map.removeOverlays(overlays);
    overlays = [];
    for (const [code, line] of Object.entries(LINES)) {
      if (options.line && options.line !== code) continue;
      for (const path of line.paths) {
        const points = path.map(code => catalog.get(code)).filter(Boolean).map(station => new sdk.Coordinate(station.lat, station.lng));
        if (points.length < 2) continue;
        overlays.push(new sdk.PolylineOverlay(points, { style: new sdk.Style({ strokeColor: line.color, strokeOpacity: 0.7, lineWidth: 2.5 }) }));
      }
    }
    map.addOverlays(overlays);
    // Polls change marker data without undoing a visitor's pan or zoom.
    const nextFit = `${options.line || ''}:${visible.map(station => station.code).sort().join(',')}`;
    if (visible.length && nextFit !== fitKey) {
      fitKey = nextFit;
      if (detail && visible.length === 1) {
        map.region = new sdk.CoordinateRegion(
          new sdk.Coordinate(visible[0].lat, visible[0].lng), new sdk.CoordinateSpan(0.025, 0.04));
      } else {
        map.showItems(annotations, { animate: false, padding: new sdk.Padding(95, 45, 65, 45) });
      }
    }
    root.dataset.state = 'ready';
  }

  loadAppleMaps().then(framework => {
    if (destroyed) return;
    sdk = framework;
    root = document.createElement('div'); root.className = 'station-map station-map--apple';
    const canvas = document.createElement('div'); canvas.className = 'station-map__apple-canvas';
    const legend = container.querySelector('.station-map__legend')?.cloneNode(true);
    root.append(canvas);
    if (legend) root.append(legend);
    // Render first, then replace the existing fallback; no blank map while authorizing.
    container.append(root);
    try {
      map = new sdk.Map(canvas, {
        mapType: sdk.Map.MapTypes.Standard,
        showsMapTypeControl: false, showsUserLocation: false,
        showsCompass: sdk.FeatureVisibility.Hidden,
        showsZoomControl: true, isRotationEnabled: false,
        region: new sdk.CoordinateRegion(new sdk.Coordinate(43.75, -79.6), new sdk.CoordinateSpan(1.5, 2.8)),
      });
      fallback.destroy(); fallback = null;
      render();
    } catch {
      root.remove(); map?.destroy(); map = null;
      if (!fallback) {
        fallback = mountSchematicMap(container, current, { onSelect });
        fallback.update(current, options);
      }
    }
  }).catch(() => {
    const caption = container.querySelector('.station-map__caption');
    if (caption) caption.textContent = 'Apple Maps unavailable · Station overview shown';
  });
  return {
    update(nextStations, nextOptions = {}) {
      current = nextStations; options = nextOptions;
      for (const station of current) catalog.set(station.code, station);
      fallback?.update(current, options);
      render();
    },
    destroy() { destroyed = true; fallback?.destroy(); map?.destroy(); root?.remove(); },
  };
}
