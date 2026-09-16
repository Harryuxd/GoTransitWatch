# Go Transit-Tracker — Project Memory

> Agents: read this file at the start of every prompt before exploring code or answering product questions.
> Keep this file current whenever features, architecture, or product decisions change.

**Last updated:** 2026-09-16 (am54)
**Branch focus:** `go-transit-v2` (Flighty shell experiment; **based on `main`** / `origin/main`, not `codex/flighty-ui-inspo` tip). Backup of old flighty-based branch: `go-transit-v2-from-flighty-backup`.
**App Store name:** Go train watch

## Product summary

Native SwiftUI iOS/iPad app for GO Transit (Metrolinx Open Data). Flighty-inspired dark UI. Optional UP Express. Monetization via **GO Rider Pro** (StoreKit).

## Tabs / shell

Root sections (`AppSection`): **My Trains · Trips · Tracking · Map · Settings**. UP Express is **not** a root tab — it lives inside Trips as a `GO | UP Express` service switch.

**V2 tab bar:** **`Tab(role: .search)` Home (`house.fill`)** first, then **My Trains · Union · Passport · Settings**. **Home / Plan trip** sheet is the default landing tab. **My Trains** = user-added trips only; **auto-removed ~2m after scheduled arrival** (history → Passport). Trips tab **removed** (Union board); **Passport** = Year in Transit. Map hidden (drag sheet down). V1/iPad: `visibleSections` unchanged.

| Tab | Role |
|-----|------|
| My Trains (V2) | Saved / Live Activity trains only; empty → CTA to Plan trip |
| Home (search tab) | V2 landing: corridor search, upcoming, discover |
| Trips | From→To route, live + full-day schedule, line filters, station pickers; GO/UP switch |
| Tracking | Active train tracking / Live Activity sessions (Pro) |
| Map | Full-screen GO network map; station detail sheet (Facilities default) |
| Settings | Preferences, Pro paywall, legal |

**Two iPhone shells (feature-flagged by `AppSettings.useTransitV2Shell`, default ON):**
- **V2 (Transit V2 / Flighty shell):** **Find My pattern** — root is **map only** (`ShellMapLayer`); root presents one always-on **native `.sheet`** whose content is `ShellMainTabChrome` (native **`TabView`**: My Trains, Trips, Settings + `Tab(role: .search)`). Search uses TabView-level `.searchable(text:)` + `.tabViewSearchActivation(.searchTabSelection)` (iOS 26+, guarded); `ShellSearchView` reads the shared query binding. Detents `[.height(120), .fraction(0.52), .large]`, `presentationBackgroundInteraction(.enabled(upThrough: .large))`, `interactiveDismissDisabled`, `presentationBackground(ShellTheme.sheetBackground)`. **Adaptive light/dark** — follows Settings → Appearance via `preferredColorScheme(settings.appearance.colorScheme)` injected on the chrome + stacked sheets; `ShellTheme` tokens are dynamic light/dark colors (light = original white Flighty look; dark = ink/elevated/paper mirroring `FlightyTheme`). Trip detail / map-lines = **stacked native `.sheet`s** on the chrome (also adaptive); **Wrapped stays forced dark** (cinematic). iPhone-only; iPad keeps `NavigationSplitView`.
- **V1 (classic):** full-screen section roots + `FloatingRootTabBar`. Toggle in Settings → Developer (DEBUG).

Onboarding: welcome → location → notifications → commute route → commute schedule (always dark).

## Free vs Pro

**Free:** schedules, live departures, map, Union-style boards / alerts, favorite routes; **on-device Ask GO** when Apple Intelligence is available.

**GO Rider Pro:** Home Screen widgets, platform numbers, trip reminders + Live Activities, train tracking (Tracked tab), commute routine, **cloud Ask GO** (`EntitledFeature.assistantCloud`).

## Key features (current)

- **Trips hub:** sticky route header (FROM/TO + swap), NextService first then merge full-day Journey schedule, parallel Journey windows, ~15m in-memory schedule cache, adaptive refresh intervals
- **Buses:** removed for now (no Plan tab / Show GO buses / bus mixing in Trips)
- **Station picker:** search, near-me, line filter pills (can lock when Schedule line scope is set)
- **Trip detail:** stops timeline, fare quotes (prefer one-way over Day Pass), consist art, pull-to-refresh; route map shows live train GPS pin when glance publishes lat/long. **V2:** corridor card with **Buy tickets** top-left; map + **`ShellStopSpine`** — map pins reflect **passed vs upcoming** (hollow **board-here** ring at origin until train arrives); faded rail ahead; **distance-to-board** caption under live GPS.
- **Train tracking / Live Activities:** ActivityKit widgets + push update path (`live-activity-server/`). CarPlay / Watch `ActivityFamily.small` — commute phases: train distance to boarding station while driving, then on-board stop spine + next stop.
- **Commute routine (Pro):** Saved weekday corridor + departure time window → repeating local notification before the window → matches today's earliest train in range → optional leave reminder or auto-track. Onboarding: route page then schedule/remind page (both skippable); editable in Settings → Commute routine.
- **UP Express:** dedicated models/service/views
- **Alerts:** service alert rows with sticky Recent / Earlier headers
- **Map station sheet:** Details · Facilities (default) · Departures · Alerts. **`StationDetailAppearance`:** `.mapDark` (map) vs `.shellLight` (V2 trip detail). **Departures** = `List` + **`ShellTripScheduleRow`** (tap → trip detail, swipe → My Trains, pull refresh, 30s live refresh).
- **Ads / Planner:** removed (AdService, AdsLab, PlannerView deleted)

## Architecture map

| Area | Primary paths |
|------|----------------|
| App entry / settings | `Go Transit-Tracker/App/` |
| Models | `Go Transit-Tracker/Models/` |
| GO + UP services | `Go Transit-Tracker/Services/` |
| ViewModels | `Go Transit-Tracker/ViewModels/ViewModels.swift` |
| Trips UI | `Views/Departures/` |
| Tracking / LA | `Support/TrainTrackingManager.swift`, `Support/LiveActivity*`, `GoTransitTrackerWidgets/` |
| Cache | `Support/TransitDataCache.swift` |
| Branding | `Support/FlightyTheme.swift`, `Support/BrandLogos.swift`, Assets |
| Store docs | `docs/app-store/` |
| LA push server | `live-activity-server/` |
| Unit tests | `Go Transit-TrackerTests/` — API JSON fixtures + Live Activity spine/push; `scripts/run-ios-tests.sh`; CI `.github/workflows/ios-unit-tests.yml` |
| UI tests | `Go Transit-TrackerUITests/` — launch + tabs + DEBUG Live Activity phases screen (`-UITesting` skips onboarding) |
| Legal site | `legal-site/` |

## Known product gaps / UX notes

- Line-unaware riders: picker defaults/inferred line filters can confuse; consider All Stations default, friendly line names, reachable-only TO after FROM, map-first pick
- Fare API uses Metrolinx schedule station codes (not always app codes)
- Trip Schedule stops may arrive as a top-level `Stops` array

## Recent change log

Keep newest first. One bullet per meaningful ship or decision.

- **2026-09-16 (pm22):** **Go Transit-TrackerUITests** — 6 UI tests (main shell, tabs, Settings → LA phases); `-UITesting` + `uitest.mainTabView` hook.
- **2026-09-16 (am48):** **Go Transit-TrackerTests** XCTest target (~157 cases): Metrolinx API decoding fixtures, Live Activity spine/builder/golden `content-state` JSON, `live-activity-server` fixture in `scripts/run-ios-tests.sh` + GitHub Actions.
- **2026-09-16 (am54):** Home chrome — **service date** (leading) and **All lines** (trailing) in one row **above** “Home” title; From/To below.
- **2026-09-16 (am53):** Home — date + All lines row; tighter spacing to Upcoming trains.
- **2026-09-16 (am52):** Home pinned chrome — service date + All lines under From/To; date removed from Home title row.
- **2026-09-16 (am51):** Trip detail **Service alerts** — “SERVICE ALERTS” + “Affecting …” on one header row.
- **2026-09-16 (am50):** V2 trip detail — **Buy tickets** top-left of corridor card; duration/stops divider + stat labels left-aligned; removed **Where's My Train?** hero image/title (map + spine card only).
- **2026-09-16 (am49):** **Express** rows — gold `ShellTheme.express` + bolt beside “Express” on V2 schedule rows; Home **All lines** menu sits under From/To selectors.
- **2026-09-16 (am48):** V2 **trip detail** stop list uses **`ShellStopSpine`** (expanded row spine); removed duplicate `StopTimelineRow` shell-light path there.
- **2026-09-15 (pm47):** **Expanded row stop spine** — trip schedule slice no longer dumps the full line when from/to matching fails; reverse-slice + chronological ordering; spine marks intermediates passed using latest stop time ≤ now.
- **2026-09-15 (pm46):** **Boarding vs delay** — shared `OriginBoardingState.shouldSurfaceDelayUI`; trip detail + V2 shell + Live Activity suppress orange/delay when train is boarding at origin (label/detail/updater aligned).
- **2026-09-15 (pm45):** **My Trains live refresh** — tab polls every 15s via `refreshMyTrainsWhileVisible` (restarts LA polling when tracking, refreshes in-window saved rows); expanded active row reloads stop spine on payload updates; spine marks passed intermediates by time/API.
- **2026-09-15 (pm44):** Removed floating **map line filter** control (and stacked Map Lines sheet entry); map floaters = layer menu + location (+ fit network when peeking).
- **2026-09-15 (pm43):** **Station sheet header scrim** — fade only in bottom 52pt (opaque through tabs); fixed tall-header gradient that let Facilities rows show through pills.
- **2026-09-15 (pm42):** V2 **sheet pinned headers** use `ShellSheetChromeFadeBackground` (sheet color → transparent) via `.shellPinnedHeader` so list/scroll content **fades under** the chrome instead of a hard clip; Home/Passport multi-row chrome + **shell-light station sheet** (header + tab pills pinned).
- **2026-09-15 (pm41):** Restored **stash LA UI** (dot spine + center `tram.fill` on Lock Screen trip card) from WIP `aa45a37`; wired **tracked-trip notifications** (`TrackedTripNotificationManager` ↔ `TrainTrackingManager`, tap → `PendingTripDeepLink` → V2 `presentTripDetail` via `ShellMainTabChrome`). Kept V2 **My Trains post-arrival prune** (did not re-apply stash 24h expiry). Skipped stash overlaps: ContentView classic shell, StoreKit monthly, alerts perf, station sheet, LA server cron delete, push secret plist.
- **2026-09-15 (pm40):** **V2 shell dark mode** — shell now respects Settings → Appearance (System/Light/Dark). `ShellTheme` colors are **dynamic light/dark** (same `UIColor { trait }` pattern as `FlightyTheme`; light = white Flighty look, dark = ink/elevated/paper) + new adaptive `fieldBackground` / `onAccent` tokens; replaced hard-coded `#F1F1F4`/`#E8E8ED`/white-on-accent literals. Removed forced `.environment(\.colorScheme, .light)` from `TransitV2RootView` / `FlightyTripDetailSheet` / `ShellSearchView` / `ShellMapLinesSheet` / `ShellTripDetailView` / embedded `SettingsView`, and the `.shellLight` `StationDetailSheet`; scheme now injected via `preferredColorScheme(settings.appearance.colorScheme)` on the chrome + stacked sheets. **Wrapped** stays forced dark; `mapDark` station-row light-surface unchanged. (Chose dynamic `ShellTheme` tokens over a new `@Environment` palette — same outcome, all `ShellTheme.*` call sites unchanged, far less churn.)
- **2026-09-15 (pm39):** Trip detail **service alerts** for trip line/corridor (`TripContextAlertsSection`); shared `ServiceAlert+TripMatching`.
- **2026-09-15 (pm38):** **Pull-to-refresh** on Home / My Trains / Union / station departures / Tracked (force schedule where applicable). Trip detail **More trains** corridor section (`ShellCorridorAlternatesSection`).
- **2026-09-15 (pm37):** Home **line filter** menu above title (default **All lines**); scopes From/To lists + upcoming rows; removed horizontal train-line chips section.
- **2026-09-15 (pm36):** Home From/To **station menus** isolated (`ShellHomeRouteSelectors` + `.equatable()`) so 1s countdown refresh doesn’t reset menu scroll.
- **2026-09-15 (pm35):** Home — **popular stations** only until first explicit From/To choice (`hasChosenShellHomeRoute`); **live refresh** wired like Trips; **Updated … ago** ticks every second.
- **2026-09-15 (pm34):** Home — removed **Frequently used**; **train line chips** show full line names (grey unselected, line color + checkmark when corridor matches).
- **2026-09-15 (pm33):** From/To station menus — **A–Z** for full network; **corridor order** when scoped to one line (`GOStation.sortedAlphabetically` / `sortedAlongLine`); Home, Trips, commute routine aligned.
- **2026-09-15 (pm32):** Station departures tab — full `ShellTripScheduleRow` + Union/Home list chrome (navigation, swipe add, refresh timer).
- **2026-09-15 (pm31):** Station sheet — tappable address → Apple Maps; trip-detail glass **×**; Home-style section labels; amenities as icon list rows.
- **2026-09-15 (pm30):** V2 trip detail stop spine uses **`StopTimelineRow` (.shellLight)** with live passed segments (was static `ShellStopSpine` — no progress).
- **2026-09-15 (pm29):** List platform chip — full-width row under endpoint times + `listRow` sizing (fixes Union shrink); station sheet **Flighty header** (meta chips, bold title, 🇨🇦 location line, shell close).
- **2026-09-15 (pm28):** V2 trip detail corridor — grey relative “Departs in …”, no UN/NI codes, station name + chevron opens light `StationDetailSheet`; shared `StationDetailPalette` / `.shellLight` appearance on map station sheet.
- **2026-09-15 (pm27):** Unified V2 train list row — `ShellTripListRow` / `ShellTripScheduleRow` / `ShellTripReminderRow` (My Trains layout everywhere: status top-right, stops chevron, yellow platform under origin, expandable `ShellStopSpine`); countdown column **75pt** (`ShellTripListLayout`).
- **2026-09-15 (pm26):** V2 search sheet title **Home** (was Plan trip); list countdown column **28pt / 13pt**.
- **2026-09-15 (pm25):** V2 list rows — **yellow/black platform chip** under origin time (`Platform 5 | 6` copy); removed left-column outlined chip.
- **2026-09-15 (pm24):** V2 trip detail — removed green **Departs in…** banner; corridor **strikethrough per endpoint** only; restored **fare + Buy tickets** link; **Where's My Train** hero (`WheresMyTrainHero`) + white title/status on art.
- **2026-09-15 (pm23):** Journey schedule dedupe — drop **transfer itineraries** when the same trip number also runs **through** from origin (fixes Union→Niagara showing 4:50 transfer + 4:59 direct as two trains).
- **2026-09-15 (pm22):** V2 trip detail header — single **line-colored GO badge** (no green monogram); duration/stops/platform row at **bottom** of scroll.
- **2026-09-15 (pm21):** V2 trip detail — hide delayed **departed** status banner; **h/m** relative times; **Where's My Train** card = live badge + map + stops (no hero/skeleton/en-route copy).
- **2026-09-15 (pm20):** V2 search tab **Home** icon; My Trains — no alerts header, status on line row, yellow platform chip, **auto-prune** arrived saved trips.
- **2026-09-15 (pm19):** V2 schedule rows — **liquid glass list +** (iOS 26+), hide add control when trip already saved; countdown column **8 / MIN** (no “IN 8 MIN” duplicate).
- **2026-09-15 (pm18):** V2 **Plan trip (+) tab first** + default landing; **My Trains** = `savedTrips` only (no discover/last-route on that tab).
- **2026-09-15 (pm17):** V2 train list rows show **time until departure** on the left (`ShellListDepartureCountdown` / `ShellTripListCountdownColumn`) instead of trip duration — e.g. `5` + `IN 5 MIN`, `1h` + `IN 15M`.
- **2026-09-15 (pm16):** Plan trip **popular stations under From/To** (`ShellPopularStationsStrip`). Trip detail **fixed Flighty header** (GO logo + metadata + route + close); **route map inside Where's My Train** when live; full station names in glance copy; standalone ROUTE card only when no glance section.
- **2026-09-15 (pm15):** Trip list **PO/UN times on one row** (`ShellTripEndpointTimesRow`). Plan-trip tab = **`Tab(role: .search)` + plus** (iOS 26 Liquid Glass trailing control). Search sheet **opens at `.large`**, detents **medium+large only** (no peek). Removed Search **Union departures** shortcut row; header **Plan trip**.
- **2026-09-15 (pm14):** V2 shell section labels use tight **`ShellTheme.sectionLabelTracking` (0.15)** — trip detail (Duration/Stops/Route/Train length), search/discover headers, train rows (`MINUTES`), passport stats, etc. (was 0.8–1.5pt tracking).
- **2026-09-15 (pm13):** **Where's My Train?** hero uses full-bleed train art (no Flighty blue gradient); glance stop labels via `GOStation.glanceStopLabel` (timeline + Stop/All cache, not raw `WATE` codes); delay badge **Delayed +2m** (fixed double `+`); spine train marker = tram icon only.
- **2026-09-15 (pm12):** V2 Union tab/sheet title **Union** (was "Union Departures"). Trip detail relative copy uses past tense after departure (**Departed 2m ago**, not "Departs … ago").
- **2026-09-15 (pm11):** V2 trip detail **Where's My Train?** — gradient hero with user train illustration, live glance status + inbound segments before boarding when Metrolinx publishes stop/motion codes; section omitted when no match/location. `TripDetailViewModel.liveActiveTrain`, `ShellWheresMyTrainSection.swift`.
- **2026-09-15 (pm10):** Search route pickers + discover. **Search** uses grey **From/To `Menu` pills** (all stations / corridor-valid TO via `GORouteLineAlignment`), swap, optional train-number field, **Upcoming trains** from `GoViewModel` for the corridor, black-icon quick rows (no circle fills), section headers **without** loose letter-spacing. **Removed Favorites** from search; **Frequently used** = recent routes + Metrolinx-popular corridors with **My Trains-style rows** (`ShellTripScheduleRow` + GO badge) via lazy `ShellRouteSearch.nextTrip`. **Popular lines** (LW/LE/KI/BR/MI) and **stations** (UN/CL/OA/BE/MO) chips apply real routes. Shared **`ShellDiscoverPanel`** on Search + **My Trains empty** (search shortcut + same discover). New helpers: `ShellRouteSearch`, `ShellTripScheduleRow`.
- **2026-09-15 (pm9):** Detail + search redesign, sheet detent, chip fix, expand fade. **New light `ShellTripDetailView`** (reuses `TripDetailViewModel` engine) replaces the dark `TripDetailView` inside `FlightyTripDetailSheet` — white ShellTheme, GO badge + date/trip header, big "From → To" title, status banner, corridor card (colored times, dual clocks, yellow platform chip, station codes), duration/stops divider, stat cards, coach art (inverted for light), light route map + `ShellLiveTrainMarker`, light stop spine (`ShellDetailStopRow`), floating **Liquid Glass** close (top-right) + bottom glass action bar (Share / Remind me / Track). Dark `TripDetailView` untouched for V1. **Search rebuilt** (`ShellSearchView`) — dropped native `.searchable`/`tabViewSearchActivation` from `ShellMainTabChrome`; custom Flighty grey search pill with `@FocusState` that auto-focuses when the Search tab is selected (`isPresentingSearchTab`); suggestions restyled to white rows (circle-icon Quick Access / Favourites / Frequently used route rows, line-color chips strip, More) and typed results are white GO-badge rows. **Union row title** = destination only (was "Union to X"). **Platform chip** no longer wraps on dual platforms (lineLimit+fixedSize). **Small sheet detent** 120→250 so ~1 train row shows above header+tab bar. Expand/collapse now uses a 0.28s ease + `.opacity` transition.
- **2026-09-15 (pm8):** Eco card + Union filter + **expandable stops**. Passport **Eco Impact card is now a green gradient** (`#0C7A3C→#0A5A2C`) with all-white content; CO₂ figure switched to Metrolinx's own stat (**~90% GHG reduction** vs driving, `distance × 0.192 × 0.90`) with a tappable "Source: Metrolinx" link ([article](https://www.metrolinx.com/en/news/transit-for-cleaner-air)). **Union filter active state no longer a green outline** — `ShellHeaderCircleButton` active now inverts to a solid dark fill + white glyph. **Trip rows expand inline to show stops** (My Trains + Union): the "· N stops" label became a chevron toggle; expanding reveals new `ShellStopSpine` (vertical hairline rail, endpoint dots + times, intermediate hollow dots) via `@State expandedIDs`. Rows switched from `Button` wrapper → `.onTapGesture` (opens detail) so the nested stops toggle works. My Trains stops from `stopCodes`; Union from line stations UN↔dest (express/nonstop stay non-expandable).
- **2026-09-15 (pm7):** Trip-row + Passport + Union pass. **Row layout reflowed** (My Trains + Union): status ("On Time"/"Delayed"/motion) moved **under the hr/MINUTES** in the left column; **platform chip moved top-right and enlarged** (`ShellPlatformChip(large:)`); added **"· N stops"** next to the line badge (My Trains from `stopCodes`; Union from line station indices between UN↔dest, "Express"/"Nonstop" fallbacks). Left column widened 86→96, separator inset → +110. **Passport eco card** — new green "Eco Impact" card showing CO₂ avoided (~0.147 kg/km net vs driving) + litres of gas not burned (shown when distance > 0). **Union header alerts icon replaced with a line filter** — `ShellSheetHeader` refactored to a generic trailing view (+ `ShellHeaderAlertsButton` / `ShellHeaderCircleButton`); Union trailing is a `Menu` Picker (All Lines + lines present) driving `lineFilter`/`displayTrips`.
- **2026-09-15 (pm6):** **Union tab now uses a custom CN Tower icon** — added `UnionTower.imageset` (template-rendering, @1x/2x/3x) and `AppSection.customTabImageName` (`.union → "UnionTower"`). `ShellMainTabChrome` builds the tab with `Tab(_:image:value:)` when a custom image exists, else `systemImage`. Template rendering means it tints with the tab bar selected/unselected colors automatically.
- **2026-09-15 (pm5):** Trip-row + alerts polish. Added **`ShellPlatformChip`** (yellow `#F5C518` capsule, `figure.walk` + `P#`, mirrors the Live Activity pill) under the duration column in My Trains + Union rows (uses `payload.platformText` / `trip.platform`). Row **times now color by status** — red (`ShellTheme.late`) when delayed/late, green (`ShellTheme.onTime`) when on time (completed = gray). Sheet-header alerts button swapped **bell → yellow `exclamationmark.triangle.fill`** (`#FFB020`, old-UI style) keeping the red unread dot. New **`ShellAlertsView`** (+ `ShellAlertDetailSheet`) = white, `ShellSheetHeader("Alerts")`, light rows/section headers/states, reuses `AlertsViewModel`; the classic dark `AlertsView` is untouched. All V2 bell entry points (My Trains, Union, Passport, embedded Settings) now present `ShellAlertsView`.
- **2026-09-15 (pm4):** Map/controls polish. **Network fit** now zooms out more and biases the whole network into the upper half when the sheet is up (`regionForNetwork` uses `controller.isMapForward`: sheet-up → larger span + south-shifted center) so the Union all-lines view isn't cut off by the medium sheet. Floating map controls are **Liquid Glass** (`glassEffect(.regular.interactive())` via `shellGlassCircle()`, iOS 26+, material fallback). **Line-picker sheet now stacks above the main sheet** instead of replacing it — moved the `.sheet(isPresented: showLineSheet)` from the root into `ShellMainTabChrome` (chrome now takes `showLineSheet` binding + `mapController`).
- **2026-09-15 (pm3):** Map now reacts to the selected tab. On the **Union** tab the persistent map switches to the **whole GO network** (`lineMode = .all` — every corridor radiates from Union), clears the single trip highlight, and fits the network; leaving Union **restores** the prior line mode and re-highlights the focused My Trains path. Driven by `TransitV2RootView.applyMapContext(for:)` (replaces `updateMapFocus()`) on selection/appear/focus changes; `lineModeBeforeUnion` remembers the pre-Union mode.
- **2026-09-15 (pm2):** V2 list + Settings polish. **List line badge:** new reusable **`GOLineBadge`** (Views/Shell) = `GO_Transit_white` logo rendered as a **template tinted to the line color** + the **line abbreviation** (`GOLine.shortName`, e.g. LW/KI/LE) — replaces the old colored dot + "GO 1234" in My Trains, Union, and Search rows. Bumped the tiny "MINUTES" caption 10→12pt. **Settings (embedded) fully redesigned** to the Flighty reference: custom white `ScrollView` (not `Form`) with uppercase section headers, full-bleed hairline separators (inset after the icon column), icon + title + chevron rows, `Menu` for Time Format, toggles for departures/stations/dev. GO Rider Pro promo pinned at top between hairlines; **Metrolinx footer card kept** (`ShellCard`-style, `Metrolinx_black`, forced light). New **appearance picker** = bare cards (no fill/stroke); selected card gets a **black ring + black icon/text**, unselected gray. Classic (non-embedded) `Form` settings + dark appearance picker untouched. Build green.
- **2026-09-15 (pm):** V2 consistency pass — **Union** now uses new white **`UnionV2View`** (ShellSheetHeader + My-Trains-style rows; tap opens the shared trip-detail sheet) instead of embedded dark `UnionView`. **Settings** gained an `embedded` mode (`SettingsView(embedded:true)`): `ShellSheetHeader("Settings")` + white background + Flighty-style **GO Rider Pro** row pinned at the top (NavigationStack kept for pushes; root bar hidden). Persistent map now **follows My Trains lines only** by default (`ShellMapController.lineMode`/`visibleLineCodes`; filters line overlays + station markers); a floating top-right **line-filter button** opens **`ShellMapLinesSheet`** to switch My Trains lines ↔ all lines or toggle individual lines.
- **2026-09-15:** V2 shell UX pass — persistent background map now **highlights the focused My Trains path** (`ShellMapController.setFocusPath`; blue casing polyline + origin/destination dots; camera fits the path, biased above the sheet). Focused trip = active tracked train else most-recent saved (`TransitV2RootView.updateMapFocus`). My Trains rows are now a real **`List`** with **swipe-to-delete** (`onDelete` → `tracker.untrack`). **Search sheet** got a fixed `ShellSheetHeader("Search")`. Whole V2 shell + its sheets set to **SF Pro Rounded** (`.fontDesign(.rounded)`). Native sheet **corner radius 28 → 44** across all V2 sheets.
- **2026-09-15:** V2 tab overhaul — tabs now **My Trains · Union · Passport · Settings** + search. **Trips tab removed**, replaced by embedded `UnionView` (departures board); new **`PassportV2View`** (scope All-Time/year, GO passport stat card, Year in Transit entry — moved out of My Trains). New **`ShellSheetHeader`** = fixed big-title header + **alerts bell** (opens `AlertsView` sheet) used by My Trains + Passport; header stays pinned while content scrolls. My Trains rows restyled Flighty-style (plain rows + hairline dividers, big "1h/28 MINUTES" duration, "From to To"). Sheet grabbers **removed** (`presentationDragIndicator(.hidden)` on chrome + stacked sheets); sheet now **resizes on drag anywhere** (`presentationContentInteraction(.resizes)`). Search now shows **live Union departures** matching the query; tapping a result **adds it to My Trains** (`TrainTrackingManager.saveToMyTrains`, non-Pro, no Live Activity) and opens its detail (Flighty add-flight). `tabSelection` coerces non-V2 sections to My Trains. Build green.
- **2026-09-14 (late):** V2 polish — tab bar trimmed to **My Trains · Trips · Settings** + search; Tracking merged into My Trains, Map tab hidden. Search wired at TabView level (`.searchable` + `.tabViewSearchActivation(.searchTabSelection)`, iOS 26 guarded). Sheet surfaces made **all white**; top spacing above sheet headers.
- **2026-09-14:** Rebased `go-transit-v2` onto **`origin/main`** (was incorrectly forked from `codex/flighty-ui-inspo` per plan text). Cherry-picked V2 commits + small fixes (`TransitHistoryStore` Combine import, `trackedTrip` notification category). Old tip preserved as `go-transit-v2-from-flighty-backup`.
- **2026-09-14:** V2 shell is now fully native — **native `.sheet`** (`presentationDetents` + `presentationBackgroundInteraction(.enabled)` + `interactiveDismissDisabled` + light `presentationBackground`) replaces the custom `ShellSheetContainer` (deleted `ShellSheet.swift`); body swaps per section via a single always-presented sheet on the `TabView`. `applyDetent` picks small (Map) vs half (others).
- **2026-09-14:** V2 shell tab bar is the **native `TabView`** (not a custom capsule): map sits behind the tab view, search is `Tab(role: .search)` (separated search button; Liquid Glass on iOS 26). Removed `ShellTabBar`; added `ShellTab` selection enum + `AppShellNavigationModel.isPresentingSearchTab`; `ShellOverlay` no longer has a `.search` case.
- **2026-09-14:** `go-transit-v2` — shipped Flighty shell Phase 1–6 on iPhone behind `AppSettings.useTransitV2Shell` (default ON, Settings→Developer toggle). New `Views/Shell/`: `ShellMapLayer`+`ShellMapController` (persistent map extracted from `MapView`), custom `ShellSheetContainer` (minimized/medium/large detents, drag on grabber only), light `ShellTheme`/`ShellCard`, `TransitV2RootView` composer, `MyTrainsV2View` (light trip cards → trip detail overlay), `FlightyTripDetailSheet` (wraps `TripDetailView` forced light = Image 11 look; delivers train-path via existing stop spine/route map), `ShellSearchView` (train-centric suggestions/More), `TrainWrappedView` (Year in Transit from `TransitHistoryStore.summary`). Overlays stack via `AppShellNavigationModel.shellOverlays`. Trips gains `GO | UP Express` segment (`.shellOpenUPExpress` opens UP sheet); removed redundant UP toolbar button on phone.
- **2026-09-14:** Restored `EntitledFeature.assistantCloud` + `PurchaseSource.assistantCloud` so Ask GO cloud paywall gating compiles on this branch
- **2026-09-08:** LA spine — never trust glance `Next` alone (3519 flapped Next=Mount Dennis before Bloor); require adjacent `Prev` passenger stop (iOS + push server)
- **2026-09-08:** LA post-boarding — never “Arrived at {origin}” when glance still At=boarding stop after Departed; strip shows **Train departed {origin}**, then **Next stop** once rolling
- **2026-09-04:** Onboarding welcome hero — 3D GO cab (`AppGOtrain3dLarge`) instead of the flat `GoWatchLogo` silhouette
- **2026-09-04:** Onboarding welcome Metal — plasma rewrite (domain-warp FBM, drifting blobs, ribbon bands, film grain, lime hotspots); `.visualEffect` + 60fps TimelineView so it no longer reads as a flat LinearGradient
- **2026-09-04:** Onboarding welcome Metal — one full-screen animated shader (TimelineView + `time`); removed page-local gradient that made green stick to TabView bottom half; clear UIKit page bg so field shows through
- **2026-09-04:** Onboarding canvas is pure black (`#000000`), not Flighty charcoal ink — welcome Metal gradient + all later steps
- **2026-09-04:** Onboarding welcome — train logo bleeds off left edge (oversized); Welcome/name/tagline left-aligned tight stack; Metal gradient green pushed to true bottom half
- **2026-09-04:** Onboarding welcome — train logo hero (`GoWatchLogo`); Welcome/name stacked tight above tagline; Metal `colorEffect` black→`#2A9C64` full-bleed on step 1 only (chrome clear so Start sits on green)
- **2026-09-04:** Onboarding — real `TabView` page style + fixed `UIPageControl` chrome (dots same Y on all 5 steps; swipe + tap); content-only pages; button stack reserves 2-row height; radar in location page content
- **2026-09-04:** Onboarding welcome — Any Distance–style dark intro (mark, Welcome to / name, tagline, Start→); entire onboarding forced `.dark` + `Color.ink` regardless of Settings appearance
- **2026-09-04:** Onboarding order — welcome → location → notifications → commute route → schedule (**Finish**); restored welcome + nearby-stations copy

- **2026-09-04:** Onboarding — shared Klarna-style layout across all pages (28pt titles, benefit rows where useful, solid paper + outlined skip/secondary capsules)
- **2026-09-04:** Commute “When you ride” UI — Calm-inspired card (time chips → wheel sheet, day circles, lead chips); Mobbin refs: Calm reminders, Hatch clock, Too Good To Go pickup windows
- **2026-09-04:** Commute — departure **time window** (not single usual time); onboarding splits into route page + schedule/remind page; matcher picks earliest train in window; legacy single-target routines migrate to +60m window
- **2026-09-04:** Onboarding welcome — app crisscross mark above “Welcome to Go train watch” (not GO Transit logo); InterwovenPathMark round caps inset so terminals aren’t clipped
- **2026-09-04:** LA approach strip copy — GPS: `{km} to {boarding}` (e.g. “8.5 km to Brampton”); no GPS: “At Malton” / “2 stops from Brampton” (dropped “Train · … from …”)
- **2026-09-03:** Alerts — device App Group cache with 10 min freshness TTL; skip Metrolinx reload when fresh; coalesce concurrent fetches (Trips/Settings/Map/Alerts); pull-to-refresh forces refresh
- **2026-09-03:** Trip detail route map — live train pin from ServiceataGlance `Latitude`/`Longitude` (poll ~15s); caption Live · Moving/Stopped from `IsInMotion`
- **2026-09-03:** CarPlay LA — drop approach “TRAIN · …” status line (platform + DEPARTS IN only); arc has no stop dots, white progress fill always, yellow `location.fill` marker
- **2026-09-01:** Commute routine — weekday repeating notification for saved FROM→TO + usual time; resolves today's trip on tap/foreground (Pro: leave reminder or auto-track); skippable onboarding step; Settings editor
- **2026-09-01:** Trips board — always merge full-day Journey schedule with NextService; stay on **Today** at end of service (no silent jump to tomorrow); boarding grace keeps departed train visible ~20 min; stale tomorrow cache resets to today
- **2026-09-01:** LA factual-only — “Boarding” only when glance `At=origin` + `isInMotion=false` (no NextService label guess); clear stale Boarding; no fake “Train approaching” / `EN ROUTE`; no clock-based spine or “left origin”; schedule fallback → “Awaiting live update”
- **2026-08-31:** LA pre-board flap (1037) — don’t trust glance `Next=` alone; clamp spine + “left origin” until At/Prev/GPS/leave-clock evidence; mirrors on push server
- **2026-08-31:** LA pre-board fix — `isInMotion` no longer counts as “left origin”; next stop / stops-left hidden until train passes boarding stop; GPS distance retained on glance flicker
- **2026-08-31:** Live Activity — removed line badge (KI/LW chip) from Lock Screen center, reminder header, and Island leading
- **2026-08-31:** Lock Screen LA center column — brand → progress dashes → route caption (no line badge)
- **2026-08-31:** CarPlay pre-board — default **approach** layout while driving (train location + DEPARTS IN); **boarding** layout only when train at platform; stop/GPS arc fallbacks + `TRAIN · EN ROUTE`; Lock Screen tracking strip mirrors train-location copy
- **2026-08-31:** CarPlay arc — solid white progress stroke + endpoint circles; brand header centered
- **2026-08-31:** CarPlay small-family station codes (BR, UN, etc.) — **10pt** (was 12pt)
- **2026-08-31:** CarPlay on-board “ARRIVES IN” counts down to **next stop** ETA (interpolated along corridor), not final destination
- **2026-08-31:** LA arrived strip — keep destination P# in bottom walk chip (not `--`); same on “Arriving at” phase
- **2026-08-30:** LA destination platform — persistent on lock card / expanded Island / CarPlay arr column + strip “Arrive · P#”; compact Island switches to dest when arriving
- **2026-08-30:** LA platform chip fix — merge Schedule/Trip stopPlatforms across polls; keep glance Next/Prev when feed drops so heading platform (e.g. Kennedy P2) doesn’t revert to `--`
- **2026-08-30:** CarPlay/Watch LA — flight-style small-family card (UN/dep/P# | DEPARTS/ARRIVES IN | BR/arr + progress arc)
- **2026-08-28:** CarPlay LA slimmed for Dashboard slot — drop line badge + walk chip + secondary line; two-row route/countdown + short status + P#
- **2026-08-28:** CarPlay Live Activity — small-family card (ink + line glow + left rail + lime/delay strip); iOS 17 still Lock Screen + Island only
- **2026-08-28:** Live Activity session cache — last board + Schedule/Trip timetable (2 min); glance still live every 15s
- **2026-08-28:** Trip 1017 LA — live-board `[UN, AL]` seed looked like “Arriving at Aldershot”; glance At=Union after the clock said “Arrived at Union”. Schedule/Trip corridor fills the spine; Arriving only within 12m of ETA; still-at-origin beats the 90s leave clock
- **2026-08-28:** LA chip shows the **heading stop’s platform** (Schedule/Trip tracks for every station), not dest-only `--` mid-trip
- **2026-08-28:** LA spine — glance `Prev`/`Next`/`At` match passenger stops exactly (`SCOT` no longer maps to Scarborough); allow correcting a too-far spine when codes are track-only
- **2026-08-28:** Origin boarding copy — train at platform pre-departure shows Boarding + Departs in … (LA, Island, trip detail); not “Departing” / “Platform departure…”
- **2026-08-28:** LA spine reset fix — exact trip-number glance match only; monotonic `lastPassedIndex` + time floor when feed misses trip (9310)
- **2026-08-28:** LA stop spine — active leg dash pulses (opacity + height) en route to next stop; respects Reduce Motion
- **2026-08-27:** LA refresh fix — ServiceataGlance `DelaySeconds` always shifts timetable corridor times (trip 2745); origin/destination stop clocks parsed separately; push server parity
- **2026-08-27:** Map fullscreen (no bottom legend); floating location btn; custom user puck; station sheet Facilities default, GoTripCard departures, AlertsView-style alerts; Alerts sticky headers
- **2026-08-27:** Tracking LA bottom status strip (Flighty-style); DEBUG Settings phase picker + widget Previews for strip QA
- **2026-08-26:** Removed bus/Plan surfaces — trains-only Trips; tabs Trips · Tracked · UP · Map · Settings
- **2026-08-26:** Pushed large App Store-readiness drop — Flighty trips UX, UP Express, onboarding, tracking/LA, caching, StoreKit, ads/planner removal, brand assets (coach consists, Metrolinx, CN Tower)
- **2026-08:** Trips load performance — paint NextService first, parallel Journeys, schedule TTL cache, adaptive poll
- **2026-08:** GO buses toggle; fare priority fix; trip stops parser fix

## Agent update rules

After any session that adds, removes, or meaningfully changes a feature:

1. Update **Key features**, **Free vs Pro**, and/or **Architecture map** if still accurate.
2. Append a dated bullet under **Recent change log**.
3. Bump **Last updated**.
4. Keep this file concise (prefer editing existing bullets over long essays).
