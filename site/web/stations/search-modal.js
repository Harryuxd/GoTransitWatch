import { createLineBadge } from './app-chips.js?v=20261110-fa1';
import { createIcon } from './icons.js?v=20261110-fa1';
import { stationPath } from './station-routes.js';

const lineNames = { LW: 'Lakeshore West', LE: 'Lakeshore East', KI: 'Kitchener', MI: 'Milton', BR: 'Barrie', RH: 'Richmond Hill', ST: 'Stouffville' };
const normalize = value => String(value || '').normalize('NFKD').replace(/[\u0300-\u036f]/g, '').toLowerCase().trim();
let instanceID = 0;
function node(tag, className, text) {
  const element = document.createElement(tag);
  if (className) element.className = className;
  if (text != null) element.textContent = text;
  return element;
}

/** A shared, accessible station picker. Selecting a result follows its durable URL. */
export function mountStationSearch(trigger, stations = []) {
  if (!trigger) return { destroy() {} };
  const id = `station-search-${++instanceID}`;
  const ordered = (Array.isArray(stations) ? stations : []).filter(station => station && typeof station.code === 'string' && typeof station.name === 'string')
    .slice().sort((a, b) => a.code === 'UN' ? -1 : b.code === 'UN' ? 1 : a.name.localeCompare(b.name, 'en-CA'));
  const dialog = node('dialog', 'station-search-dialog');
  dialog.setAttribute('aria-label', 'Find a GO station');
  const panel = node('div', 'station-search-panel');
  const header = node('div', 'station-search-header');
  const label = node('label', 'station-search-input-label');
  label.htmlFor = `${id}-input`;
  label.append(createIcon('magnifying-glass'), node('span', 'sr-only', 'Search stations'));
  const input = node('input', 'station-search-input');
  input.id = `${id}-input`; input.type = 'search'; input.placeholder = 'Search stations…'; input.autocomplete = 'off'; input.spellcheck = false;
  input.setAttribute('aria-controls', `${id}-results`);
  const closeButton = node('button', 'station-search-close');
  closeButton.type = 'button'; closeButton.setAttribute('aria-label', 'Close station search'); closeButton.append(createIcon('xmark'));
  label.append(input); header.append(label, closeButton);
  const results = node('ul', 'station-search-results');
  results.id = `${id}-results`; results.setAttribute('aria-label', 'Matching stations');
  const status = node('p', 'station-search-status sr-only'); status.setAttribute('role', 'status'); status.setAttribute('aria-live', 'polite');
  panel.append(header, results, status); dialog.append(panel); document.body.append(dialog);
  trigger.setAttribute('aria-haspopup', 'dialog'); trigger.setAttribute('aria-expanded', 'false'); trigger.setAttribute('aria-controls', id); dialog.id = id;
  let active = -1;
  let anchors = [];
  let closingTimer;
  let destroyed = false;
  let locked = false;
  let scrollPosition;
  let savedBody;
  let savedHTML;
  let returnFocus;
  const reducedMotion = window.matchMedia('(prefers-reduced-motion: reduce)');

  function lockScroll() {
    if (locked) return;
    locked = true; scrollPosition = { x: window.scrollX, y: window.scrollY };
    const body = document.body.style;
    savedBody = Object.fromEntries(['position', 'top', 'left', 'width', 'overflow', 'paddingRight'].map(property => [property, body[property]]));
    savedHTML = document.documentElement.style.overflow;
    const scrollbar = window.innerWidth - document.documentElement.clientWidth;
    if (scrollbar > 0) body.paddingRight = `${parseFloat(getComputedStyle(document.body).paddingRight) + scrollbar}px`;
    body.position = 'fixed'; body.top = `${-scrollPosition.y}px`; body.left = `${-scrollPosition.x}px`; body.width = '100%'; body.overflow = 'hidden';
    document.documentElement.style.overflow = 'hidden';
  }
  function unlockScroll() {
    if (!locked) return;
    locked = false;
    Object.assign(document.body.style, savedBody);
    document.documentElement.style.overflow = savedHTML;
    // Temporarily bypass page-level smooth scrolling when restoring the backdrop.
    const behavior = document.documentElement.style.scrollBehavior;
    document.documentElement.style.scrollBehavior = 'auto';
    window.scrollTo(scrollPosition.x, scrollPosition.y);
    document.documentElement.style.scrollBehavior = behavior;
  }
  function setActive(index, focus = true) {
    if (!anchors.length) return;
    active = Math.max(0, Math.min(anchors.length - 1, index));
    anchors.forEach((anchor, item) => anchor.classList.toggle('is-selected', item === active));
    if (focus) anchors[active].focus({ preventScroll: true });
    anchors[active].scrollIntoView({ block: 'nearest', behavior: 'instant' });
  }
  function render() {
    active = -1; anchors = []; results.replaceChildren();
    const query = normalize(input.value);
    const matches = ordered.filter(station => !query || normalize(`${station.code} ${station.name} ${(station.lines || []).map(line => `${line} ${lineNames[line] || ''}`).join(' ')}`).includes(query));
    for (const station of matches) {
      const item = node('li', 'station-search-result');
      const anchor = node('a', 'station-search-option'); anchor.href = stationPath(station);
      const mark = node('span', 'station-search-mark');
      if (station.lines?.length) mark.append(createLineBadge(station.lines[0]));
      else mark.append(createIcon('train-subway'));
      const code = node('span', 'station-search-code', station.code);
      const copy = node('span', 'station-search-copy');
      copy.append(node('span', 'station-search-name', station.name.replace(/ GO$/, '')), node('span', 'station-search-lines', (station.lines || []).map(line => lineNames[line] || line).join(' · ') || 'GO station'));
      anchor.append(mark, code, copy); item.append(anchor); results.append(item); anchors.push(anchor);
    }
    if (!matches.length) {
      const empty = node('li', 'station-search-empty');
      empty.append(node('strong', '', 'No matching stations'), node('p', '', 'Try a station name, code or GO line.'));
      const clear = node('button', 'station-search-clear', 'Clear search'); clear.type = 'button';
      clear.addEventListener('click', () => { input.value = ''; render(); input.focus(); });
      empty.append(clear); results.append(empty);
    }
    status.textContent = `${matches.length} ${matches.length === 1 ? 'station' : 'stations'} found`;
    results.scrollTop = 0;
  }
  function onClose() {
    clearTimeout(closingTimer); dialog.classList.remove('is-closing'); trigger.setAttribute('aria-expanded', 'false');
    unlockScroll();
    if (!destroyed && returnFocus?.isConnected) returnFocus.focus({ preventScroll: true });
  }
  function close(immediate = false) {
    if (!dialog.open || dialog.classList.contains('is-closing')) return;
    if (immediate || reducedMotion.matches) { dialog.close(); return; }
    dialog.classList.add('is-closing');
    closingTimer = setTimeout(() => { if (dialog.open) dialog.close(); }, 150);
  }
  function open() {
    if (destroyed || dialog.open || document.querySelector('dialog[open]')) return;
    returnFocus = trigger;
    input.value = ''; render(); lockScroll();
    try { dialog.showModal(); } catch { unlockScroll(); return; }
    trigger.setAttribute('aria-expanded', 'true'); input.focus({ preventScroll: true });
  }
  function onTrigger(event) { event.preventDefault(); open(); }
  function onShortcut(event) {
    if (!((event.metaKey || event.ctrlKey) && event.key.toLowerCase() === 'k') || event.altKey) return;
    if (document.querySelector('dialog[open]') && !dialog.open) return;
    event.preventDefault(); dialog.open ? close() : open();
  }
  function onKey(event) {
    if (event.key === 'Escape') { event.preventDefault(); close(); return; }
    if (event.key === 'ArrowDown' || event.key === 'ArrowUp') {
      if (!anchors.length) return;
      event.preventDefault();
      const current = anchors.indexOf(document.activeElement);
      if (event.key === 'ArrowUp' && current <= 0) { active = -1; anchors.forEach(anchor => anchor.classList.remove('is-selected')); input.focus(); }
      else setActive(event.key === 'ArrowDown' ? current + 1 : current - 1);
    } else if (event.key === 'Enter' && document.activeElement === input && anchors.length) {
      event.preventDefault(); anchors[active < 0 ? 0 : active].click();
    }
  }
  function onCancel(event) { event.preventDefault(); close(); }
  function onBackdrop(event) {
    if (event.target !== dialog) return;
    const rect = panel.getBoundingClientRect();
    if (event.clientX < rect.left || event.clientX > rect.right || event.clientY < rect.top || event.clientY > rect.bottom) close();
  }
  trigger.addEventListener('click', onTrigger); document.addEventListener('keydown', onShortcut);
  input.addEventListener('input', render); dialog.addEventListener('keydown', onKey); dialog.addEventListener('cancel', onCancel);
  dialog.addEventListener('close', onClose); dialog.addEventListener('click', onBackdrop); closeButton.addEventListener('click', () => close());
  return {
    destroy() {
      if (destroyed) return; destroyed = true; clearTimeout(closingTimer);
      if (dialog.open) dialog.close(); unlockScroll(); dialog.remove();
      trigger.removeEventListener('click', onTrigger); document.removeEventListener('keydown', onShortcut);
      trigger.removeAttribute('aria-controls'); trigger.removeAttribute('aria-expanded'); trigger.removeAttribute('aria-haspopup');
    },
  };
}
