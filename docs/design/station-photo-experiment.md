# Station photo layout experiment

The Settings → App & device → Station photo layout switch defaults on. Turning it off restores the existing swipeable section tabs. The new layout applies to station sheets and panes, including stations without photography. Existing `initialTab` entries scroll to their corresponding content.

The continuous page starts with the edge-to-edge hero, then train lines and the first five amenities (View more expands the rest; Show less collapses them), followed by service notices, one direction-based Performance section, the departure board, station information and buses. Weather and its request, the duplicate recent performance summary, delay charts and hourly graph are removed. Station fares and the fare-to-Union request are removed. Light-mode photography uses an eased alpha mask into the sheet background, with the title above the fade; no white overlay is placed over the photograph.

## Photo credits and reuse

Network-wide coverage now includes 72 photographs: all 71 bundled GO rail stations plus Pearson Airport. See [the complete catalogue](station-photo-catalogue.md) for current credits, source records and verification. The table below preserves the three original pilot selections.

Bundled JPEGs are resized to a maximum dimension of 1,280 pixels and cropped at display time, with gradient overlays. Derivatives of CC BY-SA photographs remain under the respective CC BY-SA version identified in their credits; these photo licences do not relicense application code. Attribution and source/licence links also appear at the bottom of each photographed station page. These are illustrative photographs, not live views.

| Station / asset | Creator | Source | Licence |
| --- | --- | --- | --- |
| Union / StationPhotoUN | Doug Letterman | [Union Station on Front Street, 2007](https://commons.wikimedia.org/wiki/File:Union_Station_on_Front_Street.jpg) | [CC BY 2.0](https://creativecommons.org/licenses/by/2.0/) |
| Brampton / StationPhotoBR | Sikander Iqbal | [Brampton Innovation District GO Station, 2024](https://commons.wikimedia.org/wiki/File:Brampton_Innovation_District_GO_Station_-_20240409-104621031.jpg) | [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/) |
| Bramalea / StationPhotoBE | Milan Suvajac | [Bramalea GO Station, 2026](https://commons.wikimedia.org/wiki/File:Brampton_ON_Bramalea-GO-Station_2026-08-03_(3).jpg) | [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/) |

## Public performance interface

`GET /api/stations?code=BR&view=performance` is additive to the existing station API. A missing code returns 400, unknown code 404, unsupported method 405, and failed storage read 503. An unconfigured data store returns a version-1 empty snapshot with null freshness and averages.

The response contains `version`, `stationCode`, `generatedAt`, `updatedAt`, `startedAt`, `approximate`, `cancellationCoverage`, `recent` arrivals/departures, `series`, `periods`, `comparisonDays`, and `normalHourly`. Period IDs are `today`, `yesterday`, `7days`, and `30days`. Totals include count, timed, onTime, late, veryLate, cancelled, and nullable averageDelayMinutes. Percentages cover confirmed events only; unknown/missed services are excluded, not treated as on time or cancelled. Recording-day coverage counts service days with at least one fresh collection poll, not complete feed coverage. Whole-day collection gaps do not count. Recovered arrival samples can predate the new collection window.

Observed arrival means a fresh, stopped train at a known passenger station. Observed departure requires a later explicit movement at that station or passenger-stop progression naming that station as the previous stop. Source timestamps are approximate event times. Known origin arrivals and terminal departures are excluded; unknown endpoints are withheld. An absent train never establishes an event or cancellation. Delays are split at 180 and 900 seconds. Only explicit station-specific cancellation evidence is counted.

The collector uses its existing minute cadence. Event identities include origin service day, trip number, start time, station, and arrival/departure type. The first event is retained. Compact per-station daily counters, hourly buckets, recent chart points, and timetables expire after 35 days; raw event deduplication records and the existing raw stopped samples retain a nine-day policy. The read endpoint fetches only the requested station’s summaries, not network-wide raw history. Event deduplication and summary increments commit in one Redis transaction. First collection backfills only supported arrival evidence from retained samples, never departures. Previously expired detail cannot be recovered. Toronto civil service days roll at 04:00, and overnight trips keep their originating service-day identity.

The legacy response retains hourly fields for compatibility; the photo page no longer displays these graphs. Today’s hourly departure observations can be compared with published station timetable averages for matching weekdays in the previous 28 days. These dots represent scheduled station calls, not historical observations or guaranteed departures. No comparison appears without available schedules. Recent observed points and future board estimates remain separate; missing estimates leave gaps.

Client and server cache requests for 30 seconds and coalesce duplicates. iOS keeps disk snapshots for offline use and labels old data. The backend endpoint and collector were deployed on 2026-12-03 for the network-wide rollout. Live counts build from confirmed observations; retained stopped samples can backfill supported arrivals. Missing history stays unknown.

## UI QA fixtures

DEBUG launches with `-UITesting -UITestStation BR -UITestStationStats` open the station page with deterministic directional-performance data. Use UN or BE for the other pilot photos, `-UITestStationDark` for dark appearance, or `-UITestClassicStation` to verify the restored tabs. These entry points and fixtures are excluded from Release builds.

## Validation — 2026-12-02

- Simulator build and signed iPhone device build succeeded. Installed the development build (1.3 / 340) on Harry’s connected iPhone 15 Pro.
- Three iOS unit tests passed for settings persistence, pilot mapping, and unavailable-data decoding. All three UI tests passed, covering favourites, scrolling, classic fallback, and dark appearance. Re-ran the hero interaction test successfully after removing the native list insets and collapsing extra notices. Inspected the full-width/top-aligned photo capture.
- TypeScript typecheck passed. Full server suite: 309 passed, one existing QA-shadow platform-alert assertion failed (`tests/qa-shadow.test.ts:655`). New event/rollup/storage tests passed, including atomic deduplication and reads bounded to a single station’s daily summaries.
- All three String Catalogs passed `xcstringstool print`. The repository localization gate still reports existing gaps in 15 app strings and nine widget strings; no format-specifier or protected-term errors. New translations are present in every supported locale and marked for human review.
- No backend production deployment was performed.

## Refinement validation — 2026-12-03

Light-mode hero now uses an eased alpha mask with the identity text above the fade. Train lines and amenities appear immediately after the hero. Station fares and their request are removed. Inspected the updated light-mode capture; the photo/favourite/scroll UI test and signed device build passed. Installed the revised build on Harry’s iPhone 15 Pro.

## Network refinements — 2026-12-03

Every bundled GO rail station and all UP Express corridor stops have an attributed offline photograph. Both the photo page and classic station alerts open the full existing alert detail sheet; its close button dismisses only the alert. Kitchener’s adaptive dark colour is brighter (`#50C996`), retaining the existing light-mode green. Its contrast is 8.23:1 against `#1C1C1C`. Amenities expand locally and reset when the station page is reopened.

The network rollout also activates the event-performance endpoint and collector. First-run backfill fetches retained observations a day at a time to bound REST response sizes. Fresh explicit `204 / No Content` train feeds are valid empty overnight boards, so startup/coverage can initialize without inventing train events; other invalid/stale/error payloads still fail closed.

## Network rollout validation — 2026-12-03

- All 72 photographs passed attribution/coverage/SHA-256/JPEG checks (24.2 MiB total); built-app unit tests confirmed images for every bundled GO rail and UP corridor stop.
- Four station-photo unit tests passed. Classic/photo-layout regression and the five/eight/five amenities + alert-detail UI flow passed. The first interaction run exposed an accessibility identifier inherited from the amenities container; removing that container identifier preserved the individual controls and rows, and the rerun passed.
- Inspected the Kitchener dark hero, expanded amenities and full alert detail screenshots. The signed phone build succeeded and was installed/launched on Harry’s iPhone 15 Pro. UI fixtures remain DEBUG/test-only.
- Backend typecheck and 61 focused tests passed. Production rollout `dpl_HVNFAMDP2Kv9CfMfJEXpT6BDqcYF` enables the existing-function performance view and collector, including bounded initial backfill and the verified empty overnight feed case. Staged performance and existing AI brief routes were checked before promotion.
- String Catalog compilation passes; View more is populated for all seven locales with translations awaiting review. The existing localization gate still reports the same 144 missing translations outside this change, with zero specifier/protected-term errors.

Post-promotion verification: the public BR performance response reported a fresh collector timestamp, one matching timetable comparison day and 313 supported retained arrivals across the 30-day view; new departure evidence starts with the new collector. Missing older departure observations are not invented. The initial post-release error scan was clean.

## Station amenities source correction — 2026-12-03

West Harbour showed only washrooms and bike racks because the legacy `find-a-station-or-stop` URL returned a 200 Next.js fallback shell with empty page props. The app now uses GO’s canonical `find-a-station/{code}/station-details` URL for every station and requires a matching station identity before accepting/caching the response. Live canonical pages reported 11 facilities for West Harbour, 15 for Brampton, 13 for Union, eight for Mount Dennis and seven for Confederation. The five-row UI cap is independent of the source count; View more reveals all known facilities.

Validation for this correction: the three new station-amenity source regression tests pass, the signed device build succeeds, and the corrected build is installed on Harry’s iPhone 15 Pro. No hardcoded facility additions were used; the extra amenities come from GO’s official station page.

## Direction-based consolidation — 2026-12-03

The photo page consumes the additive `directional` object from the same performance endpoint. It contains version/station identity/freshness and Today/Yesterday/7/30-day periods with confirmed destination groups, observed-day coverage and unclassified counts. Headings use Towards plus the published destination name. A call is identified by originating service day, trip, normalized start time and station; arrival/departure evidence refines one call instead of adding two. Explicit cancellations override timing evidence. Unknown destinations never become inferred direction groups.

The separate `station-directions:v1:` Redis namespace preserves legacy counters. Nine-day call ledgers and 35-day compact daily summaries commit together. Initial migration has a 120-second NX lease and writes initialized state last; interrupted migrations safely retry. Retained raw events can recover a destination from exact trip identity and published endpoint metadata, including origin samples, but those origin samples never fabricate arrivals. Older expired destination evidence cannot be reconstructed. Reads fetch only the requested station’s summaries and coalesce/cache for 30 seconds.

All 72 official station records were audited; Oshawa requires GO’s official facilities tab when the details route is a loading shell. See the dated audit report. The station-scoped alerts inbox preserves full-text navigation without marking unrelated network alerts read. Capsule borders are inset and overflow is feathered; the station subtitle is centred under Service alerts.

Final consolidated validation: native source/scope checks (10 tests), hero/amenities/full-alert/scoped-inbox flows and the final capsule/subtitle and directional-performance interaction reruns passed. Backend typecheck and 71 focused tests passed; rollout `dpl_G54GCHL2PxWa9EGiUEpYsdoTRzSk` is promoted and normal cron initialized confirmed destinations from retained evidence. Live WR and BR responses and the official-alert brief endpoint were verified; initial error scan was clean. The signed combined phone build was installed and launched on Harry’s iPhone 15 Pro.
