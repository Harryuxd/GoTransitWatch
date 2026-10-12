# Decisions

Lightweight index of consequential UX/product decisions. Sources: App Store docs, `memory.md`, shipped code on `codex-app-store-readiness`.

| Date | Decision | Status | Notes |
|------|----------|--------|-------|
| 2026 | Flighty-inspired **dark** charcoal + lime UI; GO line colors retained on badges/map | **KNOWN** | `FlightyTheme.swift` |
| 2026 | Primary IA sections: **My Trains, Trips, Tracking, Map, Settings**; UP Express folded into Trips (GO/UP switch), not a root tab | **KNOWN** | `AppShellNavigation.swift` |
| 2026-09-14 | **Transit V2 shell** (Flighty): persistent map + **light** draggable sheet + floating chrome + full-screen overlays on iPhone, behind `useTransitV2Shell` (default ON) | **KNOWN** | `Views/Shell/`; light `ShellTheme` only in V2, global dark tokens untouched; iPad unchanged |
| 2026 | **No account**; core schedule/map/alerts free | **KNOWN** | `docs/app-store/review-notes.md` |
| 2026 | **GO transit watch Pro** gates widgets, platform numbers, reminders/Live Activities, train tracking | **KNOWN** | Store copy + entitlements |
| 2026-10-08 | **Stricter free tier after 30-day grace:** free = next **2 departures** + map only; Pro gates full-day schedules, trip planner/Search tab, Union, My Trips tab, save-to-My-Trips, service-date picker, auto-select station, custom app icons (plus existing widgets/platforms/reminders/tracking). First 30 days stay fully unlocked with no feature paywalls. | **KNOWN** | `EntitledFeature`/`EntitlementManager` in `Shared/SharedDefaults.swift` + `Services/EntitlementManager.swift`; 2-trip cap enforced in `GoViewModel.loadScheduledTrips`. Prices/IDs still need ASC reconciliation; high-frequency gates warrant conversion/abandonment review before this is the release default. |
| 2026-10-08 | **Paywall is full-screen** (`.fullScreenCover`, not a sheet); CTA says **Continue** (gold, fixed bottom); **editorial layout only** ("GO further with Pro" + comparison table + plans). | **KNOWN** | `ProPaywallView` + `PaywallComparisonTable`. |
| 2026-10-08 | **Ads deferred:** represented only as an "Ad-free experience (coming soon)" row in the comparison table; no SDK, placements, or release-timer yet. | **KNOWN** | Supersedes "Ads removed" for planning; implementation intentionally left as a future seam. |
| 2026 | **Ads removed** from shipping build | **KNOWN** | AdService / AdsLab deleted |
| 2026 | **Planner view removed**; trip planning lives in Trips FROM→TO flow | **KNOWN** | `PlannerView` deleted; review notes may still say “Plan” — treat code as truth |
| 2026 | GO **buses opt-in** (`includeGOBuses`, default off) | **KNOWN** | Settings + ViewModels |
| 2026 | Trips UX: show **NextService immediately**, merge full-day schedule async; cache + adaptive refresh | **KNOWN** | Performance decision |
| 2026 | Fare UI prefers **one-way / Single Ride** over Day Pass when sorting quotes | **KNOWN** | Avoid misleading Day Pass price as default |
| 2026 | Permissions only when feature used (location nearby/auto-from, notifications for reminders, calendar on add) | **KNOWN** | Review notes |
| 2026-09-04 | Commute uses a **departure window** + split onboarding (route, then days/window/remind) | **KNOWN** | Replaces single “usual departure”; one daily ping before window start |
| 2026-09-04 | Onboarding is **always dark** with **pure black** canvas (`#000000`, not charcoal ink); welcome hero = **train logo** + Metal black→`#2A9C64` field; Welcome/name sit above tagline; fixed page dots | **KNOWN** | Ignores Settings appearance until `completeOnboarding()`; steps 2–5 stay solid black |
| — | Station selection for **line-unaware riders** (All Stations default, friendly names, reachable TO, map-first) | **OPEN** | Discussed; not decided/shipped as package |
| 2026-09-28 | **Tracked-trip service-alert pushes:** seed standing alerts on track start (no dump); push on **change** only; default **one digest** per update (45 min rate limit unless content changes); global ack when read/tapped; trip-specific **cancellation** → time-sensitive, other alerts → active | **KNOWN** | `ServiceAlertPushPolicy`, `TrackedTripNotificationManager`, Settings → Notifications |

No separate ADR folder in repo. Prefer updating this file (and `memory.md`) when a decision changes product behavior or IA.
