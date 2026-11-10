/** Current station weather shared by the compact heading and detailed card.
 * Meteocons SVGs animate natively; a static asset is used for reduced motion.
 */
const WEATHER_API = 'https://go-tracker-live-activity.vercel.app/api/station-weather';
const REFRESH_MS = 10 * 60 * 1000;
const DEFAULT_ATTRIBUTION = 'https://developer.apple.com/weatherkit/data-source-attribution/';
const UNIT_KEY = 'gtw-station-weather-units';
const finite = value => typeof value === 'number' && Number.isFinite(value);
const number = (value, maximumFractionDigits = 0) => new Intl.NumberFormat('en-CA', { maximumFractionDigits }).format(value);
const node = (tag, className, text) => {
  const element = document.createElement(tag);
  if (className) element.className = className;
  if (text !== undefined) element.textContent = text;
  return element;
};
function attributionURL(value) {
  try {
    const url = new URL(value);
    if (url.protocol === 'https:' && (url.hostname === 'weatherkit.apple.com' ||
      (url.hostname === 'developer.apple.com' && url.pathname === '/weatherkit/data-source-attribution/'))) return url.href;
  } catch { /* Use Apple's public attribution page. */ }
  return DEFAULT_ATTRIBUTION;
}
function friendlyCondition(value) {
  if (typeof value !== 'string' || !value.trim() || value === 'Unknown') return 'Conditions unavailable';
  const words = value.replace(/([a-z])([A-Z])/g, '$1 $2').replace(/[_-]+/g, ' ').trim();
  return words.charAt(0).toUpperCase() + words.slice(1).toLowerCase();
}
function iconName(weather) {
  // Older cached responses omit daylight. This fallback only chooses the icon
  // variant; it does not infer or change a reported weather condition.
  const hour = Number(new Intl.DateTimeFormat('en-CA', { timeZone: 'America/Toronto', hour: 'numeric', hourCycle: 'h23' }).format(new Date()));
  const day = typeof weather.daylight === 'boolean' ? weather.daylight : hour >= 7 && hour < 19;
  const variant = day ? 'day' : 'night';
  const condition = String(weather.condition || '').replace(/[\s_-]/g, '').toLowerCase();
  if (condition === 'clear') return `clear-${variant}`;
  if (['mostlyclear', 'partlycloudy'].includes(condition)) return `partly-cloudy-${variant}`;
  if (condition === 'mostlycloudy') return `overcast-${variant}`;
  if (['cloudy', 'overcast'].includes(condition)) return 'cloudy';
  if (['foggy', 'fog'].includes(condition)) return 'fog';
  if (['haze', 'hazy'].includes(condition)) return 'haze';
  if (condition === 'mist') return 'mist';
  if (condition === 'drizzle') return 'drizzle';
  if (['rain', 'heavyrain', 'sunshowers'].includes(condition)) return 'rain';
  if (['snow', 'flurries', 'heavysnow', 'blizzard', 'blowingsnow', 'sunflurries'].includes(condition)) return 'snow';
  if (['sleet', 'wintrymix', 'freezingrain', 'freezingdrizzle'].includes(condition)) return 'sleet';
  if (condition === 'hail') return 'hail';
  if (['thunderstorms', 'thunderstorm', 'isolatedthunderstorms', 'scatteredthunderstorms', 'strongstorms', 'tropicalstorm', 'hurricane'].includes(condition)) return `thunderstorms-${variant}-rain`;
  if (['windy', 'wind', 'breezy'].includes(condition)) return 'wind';
  if (['blowingdust', 'dust'].includes(condition)) return 'dust';
  if (['smoky', 'smoke'].includes(condition)) return 'smoke';
  return 'not-available';
}
function validWeather(value, code) {
  return value && value.stationCode === code && finite(value.temperatureC) &&
    typeof value.updatedAt === 'string' && Number.isFinite(Date.parse(value.updatedAt));
}

/** @returns {{refresh: () => Promise<void>, destroy: () => void}} */
export function mountStationWeather({ code, header, card }) {
  if (!card || !header || !code) throw new Error('Station weather requires a station and both hosts');
  const stationCode = String(code).toUpperCase();
  const reducedMotion = window.matchMedia('(prefers-reduced-motion: reduce)');
  let unit = 'metric';
  try { if (localStorage.getItem(UNIT_KEY) === 'imperial') unit = 'imperial'; } catch { /* Private browsing can block storage. */ }
  let weather = null;
  let failed = false;
  let loading = true;
  let destroyed = false;
  let request = null;
  let lastAttemptAt = 0;
  let lastSuccessAt = 0;

  card.classList.add('station-weather-card');
  const heading = node('div', 'station-weather-card__heading');
  const title = node('h2', null, 'Current Weather');
  title.id = 'station-weather-title';
  card.setAttribute('aria-labelledby', title.id);
  const units = node('div', 'station-weather-card__units');
  units.setAttribute('role', 'group'); units.setAttribute('aria-label', 'Weather units');
  const buttons = ['imperial', 'metric'].map(value => {
    const button = node('button', null, value === 'metric' ? 'Metric' : 'Imperial');
    button.type = 'button'; button.dataset.weatherUnit = value;
    button.addEventListener('click', () => {
      unit = value;
      try { localStorage.setItem(UNIT_KEY, unit); } catch { /* Optional preference. */ }
      render();
    });
    units.append(button); return button;
  });
  heading.append(title, units);
  const hero = node('div', 'station-weather-card__hero');
  const heroText = node('div', 'station-weather-card__current');
  const temperature = node('p', 'station-weather-card__temperature');
  const temperatureNumber = node('span', null, '—');
  const temperatureUnit = node('span', 'station-weather-card__degree', '°C');
  temperature.append(temperatureNumber, temperatureUnit);
  const condition = node('p', 'station-weather-card__condition', 'Checking current conditions…');
  heroText.append(temperature, condition);
  const image = node('img', 'station-weather-card__icon');
  image.width = 72; image.height = 72; image.alt = ''; image.hidden = true;
  hero.append(heroText, image);
  const stats = node('dl', 'station-weather-card__stats');
  const values = {};
  for (const [key, label] of [['feels', 'Feels like'], ['humidity', 'Humidity'], ['wind', 'Wind'], ['gusts', 'Gusts'], ['visibility', 'Visibility'], ['uv', 'UV index']]) {
    const group = node('div', 'station-weather-card__stat');
    const term = node('dt', null, label);
    const value = node('dd', null, '—'); values[key] = value;
    group.append(term, value); stats.append(group);
  }
  const footer = node('div', 'station-weather-card__footer');
  const updated = node('p', 'station-weather-card__updated', 'Current conditions');
  updated.setAttribute('role', 'status');
  const retry = node('button', 'station-weather-card__retry', 'Try again');
  retry.type = 'button'; retry.hidden = true; retry.addEventListener('click', () => refresh());
  const attribution = node('div', 'station-weather-card__attribution'); attribution.hidden = true;
  const brand = node('span', 'station-weather-card__brand'); brand.setAttribute('aria-label', 'Apple Weather');
  const apple = node('img'); apple.src = '/assets/fontawesome/apple.svg'; apple.width = 14; apple.height = 18; apple.alt = '';
  brand.append(apple, node('span', null, 'Weather'));
  const sources = node('a', null, 'Weather data sources'); sources.href = DEFAULT_ATTRIBUTION;
  sources.target = '_blank'; sources.rel = 'noopener';
  attribution.append(brand, sources);
  footer.append(updated, retry, attribution);
  card.replaceChildren(heading, hero, stats, footer);

  const compact = node('a', 'station-heading-weather'); compact.href = '#weather';
  const compactImage = node('img'); compactImage.width = 32; compactImage.height = 32; compactImage.alt = ''; compactImage.hidden = true;
  const compactTemperature = node('span', null, 'Weather —');
  compact.append(compactImage, compactTemperature); header.replaceChildren(compact);

  function temperatureText(value) {
    return finite(value) ? `${number(unit === 'metric' ? value : value * 9 / 5 + 32)}°${unit === 'metric' ? 'C' : 'F'}` : '—';
  }
  function speedText(value) {
    return finite(value) ? `${number(unit === 'metric' ? value : value / 1.609344)} ${unit === 'metric' ? 'km/h' : 'mph'}` : '—';
  }
  function setWeatherIcon(target, slug) {
    const src = `/assets/meteocons/${reducedMotion.matches ? 'static' : 'animated'}/${slug}.svg`;
    if (target.getAttribute('src') !== src) target.src = src;
    target.onerror = () => {
      const fallback = `/assets/meteocons/${reducedMotion.matches ? 'static' : 'animated'}/not-available.svg`;
      if (target.getAttribute('src') !== fallback) target.src = fallback;
      else target.hidden = true;
    };
    target.hidden = false;
  }
  function render() {
    if (destroyed) return;
    for (const button of buttons) button.setAttribute('aria-pressed', String(button.dataset.weatherUnit === unit));
    card.setAttribute('aria-busy', String(loading));
    retry.hidden = !failed;
    retry.textContent = loading ? 'Checking…' : 'Try again';
    if (!weather) {
      temperatureNumber.textContent = '—';
      temperatureUnit.textContent = unit === 'metric' ? '°C' : '°F';
      condition.textContent = failed ? 'Weather unavailable' : 'Checking current conditions…';
      updated.textContent = failed ? 'Current weather is temporarily unavailable. Try again shortly.' : 'Current conditions';
      compactTemperature.textContent = failed ? 'Weather unavailable' : 'Weather —';
      compact.title = failed ? 'Weather unavailable' : 'Checking station weather';
      compact.removeAttribute('aria-label');
      return;
    }
    temperatureNumber.textContent = number(unit === 'metric' ? weather.temperatureC : weather.temperatureC * 9 / 5 + 32);
    temperatureUnit.textContent = unit === 'metric' ? '°C' : '°F';
    const description = friendlyCondition(weather.condition);
    condition.textContent = description;
    compactTemperature.textContent = temperatureText(weather.temperatureC);
    compact.title = description;
    compact.setAttribute('aria-label', `${description}, ${temperatureText(weather.temperatureC)}. View station weather`);
    const slug = iconName(weather); setWeatherIcon(image, slug); setWeatherIcon(compactImage, slug);
    values.feels.textContent = temperatureText(weather.feelsLikeC);
    values.humidity.textContent = finite(weather.humidity) && weather.humidity >= 0 && weather.humidity <= 1 ? `${number(weather.humidity * 100)}%` : '—';
    values.wind.textContent = speedText(weather.windKmh);
    values.gusts.textContent = speedText(weather.windGustKmh);
    values.visibility.textContent = finite(weather.visibilityMeters) && weather.visibilityMeters >= 0 ? `${number(weather.visibilityMeters / (unit === 'metric' ? 1000 : 1609.344), 1)} ${unit === 'metric' ? 'km' : 'mi'}` : '—';
    values.uv.textContent = finite(weather.uvIndex) && weather.uvIndex >= 0 ? number(weather.uvIndex, 1) : '—';
    const observedAt = Date.parse(weather.updatedAt);
    const stale = failed || Date.now() - observedAt > 30 * 60 * 1000;
    const formattedTime = new Intl.DateTimeFormat('en-CA', { timeZone: 'America/Toronto', hour: 'numeric', minute: '2-digit' }).format(new Date(observedAt));
    updated.textContent = `${stale ? 'Last available observation' : 'Updated'} ${formattedTime} · Toronto time${stale ? ' · Conditions may have changed' : ''}`;
    card.classList.toggle('is-stale', stale);
    sources.href = attributionURL(weather.attributionURL); attribution.hidden = false;
  }
  async function refresh() {
    if (destroyed || document.hidden || request) return;
    const controller = new AbortController(); request = controller; lastAttemptAt = Date.now();
    loading = true; render();
    const timeout = setTimeout(() => controller.abort(), 15000);
    try {
      const response = await fetch(`${WEATHER_API}?code=${encodeURIComponent(stationCode)}&v=2`, { signal: controller.signal });
      if (!response.ok) throw new Error('Weather unavailable');
      const result = await response.json();
      if (!validWeather(result.weather, stationCode)) throw new Error('Weather unavailable');
      if (destroyed) return;
      weather = result.weather; failed = false; lastSuccessAt = Date.now();
    } catch {
      if (!destroyed) failed = true;
    } finally {
      clearTimeout(timeout);
      if (request === controller) request = null;
      if (!destroyed) { loading = false; render(); }
    }
  }
  const onVisible = () => {
    if (!document.hidden && Date.now() - lastSuccessAt >= REFRESH_MS && Date.now() - lastAttemptAt >= 30000) refresh();
  };
  const onMotion = () => render();
  document.addEventListener('visibilitychange', onVisible);
  reducedMotion.addEventListener('change', onMotion);
  const timer = setInterval(() => { if (!document.hidden) refresh(); }, REFRESH_MS);
  render(); refresh();
  return {
    refresh,
    destroy() {
      if (destroyed) return;
      destroyed = true; request?.abort(); clearInterval(timer);
      document.removeEventListener('visibilitychange', onVisible);
      reducedMotion.removeEventListener('change', onMotion);
      header.replaceChildren();
    },
  };
}
