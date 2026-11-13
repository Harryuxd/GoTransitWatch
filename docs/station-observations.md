# Public station dashboard and observed delay history

The public `/stations/` dashboard adapts the geographic overview and dense disruption table at https://flighty.com/airports to GO rail stations. The existing website stays static; a read-only endpoint on the Vercel backend serves sanitized operational data.

## Sources and interpretation

The collector observes Metrolinx's public train feed independently of Live Activity sessions. It does not read rider push tokens, installation IDs, diagnostic logs, saved-trip histories, or private Discord submissions. Collection continues with zero app users and is driven by the existing external minute scheduler.

A station observation requires a fresh train record reporting the train stopped at a known passenger station. Negative trip delay during staging is clamped to zero. The trip-level delay reported by GO while the train is at that station is an observation, not a measured station arrival/departure delta. Some trains pass between samples or publish internal track codes, so coverage is incomplete.

Repeated snapshots of the same trip, start time, service day, and station count once. Distinct runs remain distinct. A delay of at least three minutes counts as a trip with a reported delay. The seven-day view summarizes observed records; it is not an official on-time percentage, all scheduled trains, or an assertion about every train at that station. Unknown stations/periods display no observations. Historical collection begins at deployment; older history is not fabricated.

Source timestamps determine freshness. A successful HTTP request cannot make an old train record fresh. Failed refreshes retain the prior source time and mark it stale. Upcoming departures are an independently fetched station feed; scheduled platform and actually assigned platform remain distinct.

## Rider reports: separate future signal

A current app report describes a suspected data problem (for example, an incorrect displayed delay or a frozen Live Activity). It is not independently verified evidence that the train was late. Existing reports are forwarded to private team Discord and are not structured into public statistics. The published privacy policy limits their use to investigating and fixing transit data issues. Tracked-trip details likewise have a short-lived delivery purpose.

A future community layer can show “20 reports mentioning Brampton this week” alongside “8 distinct trips reported,” with report categories, duplicate suppression, abuse controls, and explicit opt-in/public-use language. It must not convert 20 reports about one run into 20 delayed runs. No device identifiers, rider routes, notes, or diagnostics should enter the public response. A strong station performance claim also needs a denominator: “20 of 85 observed trips had a reported delay of 3+ minutes,” not simply “Brampton was late 20 times.”

Do not retrospectively mine private Discord attachments or retain completed rider sessions for this dashboard. Public-feed collection delivers live updates and useful history without changing the installed app. A new purpose for rider submissions should have its own product and privacy disclosure rather than silently changing the current support-report flow.

## Operation and limitations

The frontend refreshes roughly once a minute while visible. Shared server caches keep visitors from polling the upstream API independently. Public API access reveals public operational aggregates only. Sample counts and source freshness must remain visible.

The station catalog is seeded from the app's bundled GOStations.swift (71 rail stations); it does not automatically discover future new stations yet. The default geographic surface uses Apple MapKit JS with clickable station annotations and GO line overlays. A schematic overview remains available when the map framework or authorization is unavailable. Flighty's branding and proprietary fonts are not reproduced. The browser does not request a rider's location.

Public source documentation: https://www.metrolinx.com/en/about-us/open-data and https://www.gotransit.com/en/partner-with-us/software-developers . Metrolinx remains the source of underlying transit data; GO transit watch produces the presentation and derived observation summaries.

## Apple Maps authorization

`GET /api/maps-token` signs ten-minute ES256 tokens on the server. Each token carries only the `mapkit_js` scope and the exact approved website origin. Missing/lookalike origins are rejected, responses use no-store, and signing failures return a generic error. `MAPKIT_PRIVATE_KEY` is a Vercel production secret; the private key is never included in website files or token responses. `MAPKIT_KEY_ID` identifies the Maps-enabled key. `MAPKIT_TEAM_ID` may be set separately; the existing Apple team identifier is the fallback.

Production website origins include gotransitwatch.ca and its www/legacy aliases. The local development origin on port8765 is separately allowed for browser checks. Other domains are not authorized automatically. The map SDK obtains refreshed tokens via its authorization callback. Public station data remains independent of this token service.

Validation covers signature verification, issuer/key ID, expiration, scope, exact origin matching, rejected methods/origins and redacted configuration failures. Local browser verification confirmed Apple accepted the supplied key, loaded tiles, displayed station annotations and opened the station dialog.

## Station detail pages and weather
Run `node scripts/build-station-pages.mjs` after changing the detail template or station catalog. Each station has a durable URL, seven service-day observation chart, departure board, notices and Apple map.
Weather uses the existing MapKit private key on the server and requires `WEATHERKIT_SERVICE_ID` for the registered Apple WeatherKit Services ID. Current conditions are cached for ten minutes and return only public weather fields. The page displays Apple attribution with live weather; unavailable weather is never replaced with fabricated readings.

WeatherKit production configuration now uses `com.harryuxd.gotransittracker` with the existing Apple map signing key. Direct Apple verification on 2026-11-10 returned HTTP 401 with reason `NOT_ENABLED`. Weather remains unavailable pending Apple Developer configuration; check WeatherKit registration for the identifier and WeatherKit permission on key P54WFU7F9J. This is an account-side prerequisite, not a successful weather launch.

### WeatherKit enabled (November 10, 2026)
Apple-side registration was corrected and key 5BF5CR4AQT returned a successful current-weather response. Production now uses separate WEATHERKIT_PRIVATE_KEY / WEATHERKIT_KEY_ID secrets with the existing service ID; Maps keeps its existing key. Production station weather returned HTTP 200 and actual current conditions. Apple Weather branding and its data-source attribution link are visible whenever weather is loaded. Weather cache remains ten minutes. Backend release: dpl_2FxXFm2Z8mDMEZDhVNBPoYxkFkPt.

Site icons now use a selected, locally hosted Font Awesome Free 7.3.1 SVG set. License/attribution is in site/web/assets/fontawesome/LICENSE.txt. Scheduled chip contents use gradient text and gradient SVG fills with darker shades for readable contrast. iOS gate changes are deferred to docs/next-app-release-todo.md.
