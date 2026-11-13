# StationWeather specification
Target files: site/web/stations/station-weather.js and station-weather.css only.
Screenshots: docs/design-references/flighty-com-bb03749e/airports-miami-intl-mia-b8dfa812/desktop-top.png and mobile-full.png.
Interaction: time-driven live weather refresh + click metric/imperial; Meteocons native SVG animation.
Existing static website, app palette and readable typography remain authoritative over original tiny fonts.

## Source appearance and hierarchy
Miami detail heading shows local time then a 12px weather icon and 14px/20px temperature (gap8px between time and weather, gap6px icon/temp). Adapt to compact header host #station-heading-weather with 24–32px icon,16px temperature, condition accessible name. Place beside existing Toronto clock. Clicking it scrolls to weather card.
Bottom source Current Weather card: desktop grid 3cols, card about426.7px wide, radius16px, background rgb250/250/250, padding28px (24mobile), innergap28px; mobile390 card342px wide. Current Weather title20px/28bold; header controls Imperial/Metric,34px high, padding8/12, rounded12, 150ms color transition. Adapt controls to44px and app lime active.
Main current temp large about48px+unit superscript, condition below16px. Weather icon72px to right. Secondary stats grid grouped separators: source cloud ceiling, visibility,wind,gust; adapt to useful station weather, NOT airport VFR/METAR labels.
Use app canvas#f2f4f7, ink#111114, secondary#6c6c70, accentgreen#3e8314, lime#b6dc79. Use rem sizes: title1.5rem; main temp3.5rem; body1rem; supporting.9375rem. FontAwesome for small weather measurement symbols optional; native text labels are sufficient.

## Implementation API
Export mountStationWeather({code,header,card}) -> {destroy(),refresh()}.
Fetch https://go-tracker-live-activity.vercel.app/api/station-weather?code=… with timeout15sec; refresh every10minutes when visible and on visibility return if stale. Abort/cleanup listeners and timers. Handle pagehide/bfcache without permanently breaking restored page. Render real data, unavailable/error state +retry; do not invent forecasts/aviation stats.
Public response {weather:{stationCode,updatedAt,temperatureC,feelsLikeC,condition,humidity,windKmh,windGustKmh,visibilityMeters,uvIndex,daylight,precipitation,attributionURL}}. New nullable fields may be absent from oldcache: render —.
Header and card must share state and selected unit (Metric default, persist in localStorage optional). Metric °C/km/h/km; Imperial °F/mph/mi. Humidity0..1 ->%; UV raw. Source time Toronto using Intl. Say Current conditions and Updated; never METAR.
Card statgrid: Feels like,Humidity,Wind,Gusts,Visibility,UV index (omit unknown optional values or show —). Header condition/title friendly map (PartlyCloudy->Partly cloudy; Clear->Clear; MostlyCloudy etc). Source Updated at time; real Apple attribution visible with all data.
Reuse Apple Weather mark from /assets/fontawesome/apple.svg (<img alt='' width14 height18> + Weather wordmark with accessible label Apple Weather); legal link default https://developer.apple.com/weatherkit/data-source-attribution/. Only accept HTTPS weatherkit.apple.com or developer.apple.com/weatherkit/data-source-attribution/ attribution URLs.
Use Meteocons assets from /assets/meteocons/animated/{slug}.svg and static/{slug}.svg. Root downloads those files and README/LICENSE. Condition map robust: clear-day/night,partly-cloudy-day/night,overcast-day/night,cloudy,fog,haze,mist,drizzle,rain,snow,sleet,hail,thunderstorms-day/night-rain,wind,dust,smoke. Use actual daylight boolean; fallback time Toronto if absent (explicitly only icon/day variant assumption). Unknown condition: not-available, never clear.
Use matchMedia(prefers-reduced-motion: reduce) to swap to staticasset on change and cleanlistener; no JS animationruntime. Images explicit dimensions72; header32. Keep alt descriptive or decorative where conditiontext repeated.
Root integrates hosts, removes oldweathercode, adds CSS. Only write these two files.

## Responsive and states
Desktop card can fill an allocated grid column (minwidth0); parent root decides placement. Mobile320 nooverflow, unitcontrols wrap, statgrid2cols, mainweatherrowflex. Tablet same. Header compact status remains unknown until validdata, no fabricateddegree.
Loading/card retains measured space, skeleton text Checking current conditions. Failure shows Weather unavailable and retry44px. Keep existing valid data with visibly stale note if refresh fails. Do not expose providererrors/credentials.
Assets: Meteocons animated/static SVGs from npm @meteocons/svg and @meteocons/svg-static; preserve attribution. Source airport icons and live Miami values are reference only, never copied as station weather.
