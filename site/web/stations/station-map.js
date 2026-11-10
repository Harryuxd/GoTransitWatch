/** A geographic GO rail overview. Uses public station coordinates, never rider locations. */
const SVG_NS = 'http://www.w3.org/2000/svg';
export const LINES = {
  LW: { color: '#98002E', paths: [['UN', 'EX', 'MI', 'LO', 'PO', 'CL', 'OA', 'BO', 'AP', 'BU', 'AL'], ['AL', 'HA'], ['AL', 'WR', 'CF', 'SCTH', 'NI']] },
  LE: { color: '#EE3124', paths: [['UN', 'DA', 'SC', 'EG', 'GU', 'RO', 'PIN', 'AJ', 'WH', 'OS']] },
  KI: { color: '#008652', paths: [['UN', 'BL', 'MD', 'WE', 'ET', 'MA', 'BE', 'BR', 'MO', 'GE', 'AC', 'GL', 'KI', 'SF']] },
  MI: { color: '#F58220', paths: [['UN', 'KP', 'DI', 'CO', 'ER', 'SR', 'ME', 'LS', 'ML']] },
  BR: { color: '#003768', paths: [['UN', 'DW', 'RU', 'MP', 'KC', 'AU', 'NE', 'EA', 'BD', 'BA', 'AD']] },
  RH: { color: '#0097A9', paths: [['UN', 'OR', 'OL', 'LA', 'RI', 'GO', 'BM']] },
  ST: { color: '#7C4D25', paths: [['UN', 'DA', 'SC', 'KE', 'AG', 'MK', 'UI', 'CE', 'MR', 'MJ', 'ST', 'LI']] },
};
const KEY_LABELS = new Set(['UN', 'BR', 'MO', 'KI', 'SF', 'OA', 'AL', 'HA', 'NI', 'OS', 'AD', 'BM', 'LI', 'ML', 'EX']);
const SHORELINE = [
  [-80.1, 43.19], [-79.94, 43.21], [-79.86, 43.25], [-79.84, 43.28], [-79.86, 43.30],
  [-79.82, 43.32], [-79.77, 43.35], [-79.70, 43.40], [-79.64, 43.49], [-79.59, 43.54],
  [-79.55, 43.58], [-79.49, 43.60], [-79.44, 43.62], [-79.40, 43.63], [-79.36, 43.65],
  [-79.31, 43.67], [-79.26, 43.71], [-79.20, 43.75], [-79.13, 43.78], [-79.08, 43.81],
  [-78.99, 43.84], [-78.88, 43.86], [-78.74, 43.88], [-78.5, 43.93],
  [-77.6, 43.98], [-75, 44.1], [-75, 42.9], [-79.0, 43.0], [-79.14, 43.25], [-79.35, 43.27], [-79.54, 43.27],
  [-79.68, 43.24], [-79.76, 43.24], [-79.84, 43.26], [-79.94, 43.20], [-80.1, 43.19],
];
const PLACE_LABELS = [
  ['TORONTO', -79.35, 43.73], ['MISSISSAUGA', -79.66, 43.60], ['BRAMPTON', -79.81, 43.75],
  ['HAMILTON', -79.96, 43.24], ['KITCHENER', -80.48, 43.52], ['BARRIE', -79.72, 44.42],
  ['OSHAWA', -78.87, 43.94], ['NIAGARA', -79.18, 43.07],
];

function svgElement(tag, attributes = {}) {
  const node = document.createElementNS(SVG_NS, tag);
  for (const [key, value] of Object.entries(attributes)) node.setAttribute(key, String(value));
  return node;
}

function statusFor(station) {
  const live = station.live;
  if (!live || !Number.isFinite(live.trains) || live.trains < 1 || live.maxDelayMinutes == null) return 'unknown';
  if (live.maxDelayMinutes >= 10) return 'disrupted';
  if (live.maxDelayMinutes >= 3) return 'delayed';
  return 'observed';
}

function descriptionFor(station) {
  const status = statusFor(station);
  if (status === 'unknown') return 'No recent live observations';
  if (status === 'observed') return 'Recent observation, no reported delay of 3 minutes or more';
  return `${Math.round(station.live.maxDelayMinutes)} minute reported delay`;
}

/**
 * @param {HTMLElement} container
 * @param {Array<{code:string,name:string,lat:number,lng:number,lines:string[],live?:object}>} stations
 * @param {{onSelect?:(code:string)=>void}} options
 */
export function mountSchematicMap(container, stations, { onSelect = () => {} } = {}) {
  const catalog = new Map(stations.map(station => [station.code, station]));
  let current = [...catalog.values()];
  let selectedLine = '';
  let selectedCode = '';
  let destroyed = false;
  let frame = 0;
  const root = document.createElement('div');
  root.className = 'station-map';
  root.setAttribute('aria-label', 'Geographic GO rail station overview');
  const svg = svgElement('svg', { class: 'station-map__geography', 'aria-hidden': 'true' });
  const markers = document.createElement('div');
  markers.className = 'station-map__markers';
  const caption = document.createElement('p');
  caption.className = 'station-map__caption';
  caption.textContent = 'GO rail network · Select a station to explore';
  const legend = document.createElement('div');
  legend.className = 'station-map__legend';
  legend.setAttribute('aria-label', 'Station observation legend');
  for (const [type, label] of [['observed', 'Observed'], ['delayed', '3+ min'], ['disrupted', '10+ min'], ['unknown', 'No sample']]) {
    const item = document.createElement('span');
    item.className = `station-map__legend-item station-map__legend-item--${type}`;
    const dot = document.createElement('i');
    dot.setAttribute('aria-hidden', 'true');
    item.append(dot, document.createTextNode(label));
    legend.append(item);
  }
  root.append(svg, markers, caption, legend);
  container.replaceChildren(root);

  function render() {
    if (destroyed) return;
    const focusedCode = root.contains(document.activeElement) ? document.activeElement?.dataset?.stationCode : null;
    const width = Math.max(320, root.clientWidth);
    const height = root.clientHeight || 510;
    svg.setAttribute('viewBox', `0 0 ${width} ${height}`);
    const all = [...catalog.values()];
    const visible = current.filter(station => Number.isFinite(station.lat) && Number.isFinite(station.lng) && (!selectedLine || station.lines.includes(selectedLine)));
    const located = all.filter(station => Number.isFinite(station.lat) && Number.isFinite(station.lng));
    const fit = selectedLine && visible.length > 1 ? visible : located;
    if (!fit.length) {
      svg.replaceChildren();
      markers.replaceChildren();
      return;
    }
    const cosLatitude = Math.cos(43.8 * Math.PI / 180);
    const west = Math.min(...fit.map(s => s.lng)) - 0.10;
    const east = Math.max(...fit.map(s => s.lng)) + 0.10;
    const south = Math.min(...fit.map(s => s.lat)) - 0.09;
    const north = Math.max(...fit.map(s => s.lat)) + 0.09;
    const padX = width < 640 ? 27 : 56;
    const padTop = 94;
    const padBottom = 55;
    const availableWidth = width - padX * 2;
    const availableHeight = height - padTop - padBottom;
    const scale = Math.min(availableWidth / ((east - west) * cosLatitude), availableHeight / (north - south));
    const mapWidth = (east - west) * cosLatitude * scale;
    const mapHeight = (north - south) * scale;
    const offsetX = (width - mapWidth) / 2;
    const offsetY = padTop + (availableHeight - mapHeight) / 2;
    const project = (lng, lat) => [offsetX + (lng - west) * cosLatitude * scale, offsetY + (north - lat) * scale];
    const points = coordinates => coordinates.map(([lng, lat]) => project(lng, lat).join(',')).join(' ');
    const fragment = document.createDocumentFragment();
    fragment.append(svgElement('polygon', { points: points(SHORELINE), class: 'station-map__lake' }));
    fragment.append(svgElement('polyline', { points: points(SHORELINE.slice(0, 25)), class: 'station-map__shore' }));
    // Thin geographic reference lines, not street-map tiles.
    for (let lat = 43; lat < 44.8; lat += 0.25) {
      const a = project(-82, lat), b = project(-78, lat);
      fragment.append(svgElement('line', { x1: a[0], y1: a[1], x2: b[0], y2: b[1], class: 'station-map__grid' }));
    }
    for (const [code, line] of Object.entries(LINES)) {
      for (const path of line.paths) {
        const stops = path.map(code => catalog.get(code)).filter(Boolean);
        if (stops.length < 2) continue;
        fragment.append(svgElement('polyline', {
          points: stops.map(s => project(s.lng, s.lat).join(',')).join(' '),
          fill: 'none', stroke: line.color, 'stroke-width': selectedLine === code ? 3.5 : 2.2,
          'stroke-linecap': 'round', 'stroke-linejoin': 'round', opacity: selectedLine && code !== selectedLine ? 0.13 : 0.65,
        }));
      }
    }
    for (const [label, lng, lat] of PLACE_LABELS) {
      const [x, y] = project(lng, lat);
      if (x < 35 || x > width - 35 || y < 80 || y > height - 45) continue;
      const text = svgElement('text', { x, y, class: 'station-map__place', 'text-anchor': 'middle' });
      text.textContent = label;
      fragment.append(text);
    }
    const [lakeX, lakeY] = project(-79.25, 43.43);
    const lakeLabel = svgElement('text', { x: lakeX, y: lakeY, class: 'station-map__lake-name', 'text-anchor': 'middle' });
    lakeLabel.textContent = 'Lake Ontario';
    fragment.append(lakeLabel);
    svg.replaceChildren(fragment);
    const markerFragment = document.createDocumentFragment();
    const placedLabels = [];
    // Reserve space for the selected station and important hubs before smaller labels.
    const ordered = [...visible].sort((a, b) => Number(b.code === selectedCode) - Number(a.code === selectedCode) || Number(KEY_LABELS.has(b.code)) - Number(KEY_LABELS.has(a.code)) || a.code.localeCompare(b.code));
    for (const station of ordered) {
      const [x, y] = project(station.lng, station.lat);
      const status = statusFor(station);
      const marker = document.createElement('button');
      marker.type = 'button';
      marker.dataset.stationCode = station.code;
      marker.className = `station-map__marker station-map__marker--${status}`;
      marker.style.left = `${x / width * 100}%`;
      marker.style.top = `${y / height * 100}%`;
      marker.setAttribute('aria-label', `${station.name}: ${descriptionFor(station)}`);
      marker.setAttribute('aria-pressed', String(station.code === selectedCode));
      marker.title = `${station.name} · ${descriptionFor(station)}`;
      const dot = document.createElement('span');
      dot.className = 'station-map__dot';
      dot.setAttribute('aria-hidden', 'true');
      const label = document.createElement('span');
      label.className = 'station-map__code';
      label.textContent = station.code;
      label.setAttribute('aria-hidden', 'true');
      const showLabel = station.code === selectedCode || ((KEY_LABELS.has(station.code) || selectedLine) && !placedLabels.some(([px, py]) => Math.abs(px - x) < 49 && Math.abs(py - y) < 36));
      if (showLabel) {
        marker.classList.add('station-map__marker--labelled');
        placedLabels.push([x, y]);
      }
      if (station.code === selectedCode) marker.classList.add('station-map__marker--selected');
      marker.append(dot, label);
      marker.addEventListener('click', () => onSelect(station.code));
      markerFragment.append(marker);
    }
    markers.replaceChildren(markerFragment);
    if (focusedCode) {
      const restored = [...markers.children].find(marker => marker.dataset.stationCode === focusedCode);
      restored?.focus({ preventScroll: true });
    }
  }

  function scheduleRender() {
    cancelAnimationFrame(frame);
    frame = requestAnimationFrame(render);
  }
  const resizeObserver = new ResizeObserver(scheduleRender);
  resizeObserver.observe(root);
  render();
  return {
    update(nextStations, options = {}) {
      current = nextStations;
      for (const station of nextStations) catalog.set(station.code, station);
      selectedLine = options.line || '';
      selectedCode = options.selectedCode || '';
      render();
    },
    destroy() {
      destroyed = true;
      cancelAnimationFrame(frame);
      resizeObserver.disconnect();
      root.remove();
    },
  };
}
