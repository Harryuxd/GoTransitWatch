# Go Transit-Tracker — Project Memory

> Agents: read this file at the start of every prompt before exploring code or answering product questions.
> Keep this file current whenever features, architecture, or product decisions change.

**Last updated:** 2026-09-14  
**Branch focus:** `go-transit-v2` (Flighty shell experiment; forked from `codex/flighty-ui-inspo`)  
**App Store name:** Go train watch

## Product summary

Native SwiftUI iOS/iPad app for GO Transit (Metrolinx Open Data). Flighty-inspired dark UI. Optional UP Express. Monetization via **GO Rider Pro** (StoreKit).

## Tabs / shell

Root sections (`AppSection`): **My Trains · Trips · Tracking · Map · Settings**. UP Express is **not** a root tab — it lives inside Trips as a `GO | UP Express` service switch.

| Tab | Role |
|-----|------|
| My Trains | Home base: tracked/saved trains as light Flighty cards, plan-a-trip, Year in Transit entry |
| Trips | From→To route, live + full-day schedule, line filters, station pickers; GO/UP switch |
| Tracking | Active train tracking / Live Activity sessions (Pro) |
| Map | Full-screen GO network map; station detail sheet (Facilities default) |
| Settings | Preferences, Pro paywall, legal |

**Two iPhone shells (feature-flagged by `AppSettings.useTransitV2Shell`, default ON):**
- **V2 (Transit V2 / Flighty shell):** all native components — one persistent `ShellMapLayer` behind a **native SwiftUI `TabView`** (five section `Tab`s + `Tab(role: .search)` = separated search button, Liquid Glass on iOS 26), and a **native `.sheet`** with `presentationDetents` ([.height(120), .fraction(0.5), .large]) as the draggable home sheet whose body swaps per section. Sheet uses `presentationBackgroundInteraction(.enabled)` (map + tab bar stay live), `interactiveDismissDisabled` (home surface, not a modal), light `presentationBackground`. Trip detail / Wrapped open as native `.fullScreenCover` overlays (`AppShellNavigationModel.shellOverlays`). iPhone-only; iPad keeps `NavigationSplitView`.
- **V1 (classic):** full-screen section roots + `FloatingRootTabBar`. Toggle in Settings → Developer (DEBUG).

Onboarding: welcome → location → notifications → commute route → commute schedule (always dark).

## Free vs Pro

**Free:** schedules, live departures, map, Union-style boards / alerts, favorite routes; **on-device Ask GO** when Apple Intelligence is available.

**GO Rider Pro:** Home Screen widgets, platform numbers, trip reminders + Live Activities, train tracking (Tracked tab), commute routine, **cloud Ask GO** (`EntitledFeature.assistantCloud`).

## Key features (current)

- **Trips hub:** sticky route header (FROM/TO + swap), NextService first then merge full-day Journey schedule, parallel Journey windows, ~15m in-memory schedule cache, adaptive refresh intervals
- **Buses:** removed for now (no Plan tab / Show GO buses / bus mixing in Trips)
- **Station picker:** search, near-me, line filter pills (can lock when Schedule line scope is set)
- **Trip detail:** stops timeline, fare quotes (prefer one-way over Day Pass), consist art, pull-to-refresh; route map shows live train GPS pin when glance publishes lat/long
- **Train tracking / Live Activities:** ActivityKit widgets + push update path (`live-activity-server/`). CarPlay / Watch `ActivityFamily.small` — commute phases: train distance to boarding station while driving, then on-board stop spine + next stop.
- **Commute routine (Pro):** Saved weekday corridor + departure time window → repeating local notification before the window → matches today's earliest train in range → optional leave reminder or auto-track. Onboarding: route page then schedule/remind page (both skippable); editable in Settings → Commute routine.
- **UP Express:** dedicated models/service/views
- **Alerts:** service alert rows with sticky Recent / Earlier headers
- **Map station sheet:** Details · Facilities (default) · Departures (`GoTripCard`) · Alerts (AlertsView-style)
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
| Legal site | `legal-site/` |

## Known product gaps / UX notes

- Line-unaware riders: picker defaults/inferred line filters can confuse; consider All Stations default, friendly line names, reachable-only TO after FROM, map-first pick
- Fare API uses Metrolinx schedule station codes (not always app codes)
- Trip Schedule stops may arrive as a top-level `Stops` array

## Recent change log

Keep newest first. One bullet per meaningful ship or decision.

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
