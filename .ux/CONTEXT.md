# Project context

## Product

**KNOWN** (source: `memory.md`, `docs/app-store/app-store-connect-copy.md`): Native SwiftUI iOS/iPad app **GO transit watch** — GO Transit companion using Metrolinx Open Data. Flighty-inspired dark UI. Optional UP Express. Monetized via **GO transit watch Pro** (StoreKit monthly + lifetime).

**Major journeys**
- Pick FROM → TO, browse live + full-day trips, open trip detail (stops, fare, consist)
- Track a train → Live Activity / Tracked tab (Pro)
- Check UP Express
- Browse map + station detail (amenities, etc.)
- Union departures via Trips hub sheet
- Onboarding (welcome → location → notifications → commute route → commute schedule; permanent dark)

**Tabs:** My Trains · Trips · Tracking · Map · Settings (UP Express folded into Trips as a GO/UP switch). iPhone runs one of two shells behind `AppSettings.useTransitV2Shell` (default ON): **V2** = persistent map + light draggable sheet (per-tab body) + floating icon tab bar/search FAB + full-screen overlays (search/trip detail/Wrapped); **V1** = classic full-screen roots + `FloatingRootTabBar`. iPad keeps `NavigationSplitView`.

**Free:** schedules, live departures, map, alerts/Union board, favorite routes.  
**Pro:** widgets, platform numbers, trip reminders + Live Activities, train tracking.

**Constraints:** No account. Location/notifications/calendar/Live Activities requested only when the related feature is used. Ads/planner removed from this build.

## Users and evidence

**INFERRED** (from App Store copy + product shape): GO / UP Express riders who want faster schedules, departures, map, and Pro tracking/reminders — not ticket sales (tickets deep-link out to GO).

**UNKNOWN:** No user research, personas, analytics dashboards, or support-feedback corpus in this repo.

**Evidence / product truth locations**
- `memory.md` — living feature map for agents
- `docs/app-store/` — store copy, privacy, review notes, release checklist
- Conversation/product notes: station-picker friction for riders who don’t know line codes

## Engineering

**KNOWN**
- Stack: SwiftUI, WidgetKit/ActivityKit, StoreKit, Metrolinx Open Data (+ UP Express service)
- Primary app: `Go Transit-Tracker/`; widgets: `GoTransitTrackerWidgets/`
- Live Activity push: `live-activity-server/` (Vercel)
- Public web: Framer → `gotrainwatch.ca` (`framer-components/`, `docs/gotrainwatch-hosting.md`). `legal-site/` archived.
- Branch focus: `codex-app-store-readiness`
- No Storybook; no separate design repo in tree

**UX-affecting technical notes**
- Trips paints NextService first, then merges full-day Journey windows (parallel + cache)
- Fare API wants Metrolinx schedule station codes (not always app codes)
- Optional GO buses via `includeGOBuses` (default off)

## Accessibility

**KNOWN:** Spot VoiceOver labels / hints on key controls (route header, alerts, UP, trip detail, some departures prototypes); `accessibilityReduceMotion` respected in shimmer.

**ASSUMED:** Aim for solid VoiceOver + Dynamic Type on primary flows; no formal WCAG/policy doc or a11y test checklist in repo.

**UNKNOWN:** Audit coverage, Dynamic Type stress-testing standards, VoiceOver QA process.

## Terminology

| Term | Meaning |
|------|---------|
| Trips | Main FROM→TO schedule/departures hub |
| Tracked | Active/completed tracked trains (Pro) |
| GO transit watch Pro | Paid unlock (widgets, platforms, reminders, tracking) |
| Line / corridor | GO rail line (KI, LW, ST, …); official hex on badges/map |
| Station codes | Short codes (e.g. UN, BR); schedule API may differ from app codes |
| NextService | Live/near-term departures feed |
| Journey | Full-day schedule windows |
| Consist | Coach count / train length art |
| Live Activity | Lock Screen / Dynamic Island trip tracking |
| UP | UP Express |

Prefer plain line names in UI copy where riders see them (`FlightyTheme.lineChipTitle` → “Stouffville line”); avoid jargon like “consist” in rider-facing labels when a clearer word exists (e.g. coaches).

## Unknowns

- Who the primary rider segments are beyond “GO/UP riders” (commuter vs occasional, line knowledge)
- Whether station selection should default to All Stations / destination-first (open UX gap)
- Formal accessibility bar for App Store / team QA
- Whether any Figma or external brand kit is the visual source of truth outside code
