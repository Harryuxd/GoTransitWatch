# Proposal

## Why

The UP Express tab is tried but rarely reused. Over the 30 days to 2026-11-23, 57 of 150 App Store riders opened it, 9 came back on a second day, and 3 opened a trip from it. Bus riders have no tab: buses can only be planned in Search, which is a Pro feature, while Routes is locked to trains.

Bus demand is not measured yet, because no released build records a line or route. This change also adds the tracking needed to judge it.

## What Changes

- The fourth tab becomes **Buses**. Tab order: Routes, My Trips, Union, Buses, Search.
- Buses is a stop-to-stop board: pick From and To, see upcoming bus trips. It remembers the last pair.
- Buses schedules are **free for everyone**: no departure cap, no Pro teaser, and a free date picker. Free riders see ads in the list, in the existing departure-list placement. Pro and preview riders see no ads.
- Actions that are Pro everywhere stay Pro on Buses: saving to My Trips, reminders and tracking. (Assumption: "free" covers the Buses schedules.)
- **BREAKING** (navigation): the UP Express tab is removed. UP Express becomes an entry in the Routes line menu, which shows the existing UP Express board inside Routes with the same access rules as today.
- Opening UP Express from elsewhere in the app lands on Routes with UP Express chosen.
- Analytics: a Buses screen view, a Buses trip source and a stop-pair-chosen event that carries no stop names. The UP Express screen view continues, logged when it is chosen in Routes.
- Bus Live Activity: the Lock Screen leave time is no longer cut off, and the compact Dynamic Island shows the time left when the gate is unknown.

Out of scope: route-number-first browsing, a departures-from-one-stop board, live bus positions, bus widgets, Search gating, and UP Express in the Routes From/To pickers.

## Capabilities

### New Capabilities
- `buses-board`: The Buses tab: choosing stops, the board and its states, free access, ads, and usage tracking.
- `up-express-in-routes`: How riders reach and leave UP Express from Routes, and how other entry points lead there.
- `bus-live-activity`: What bus cards show on the Lock Screen and in the compact Dynamic Island before departure.

### Modified Capabilities

_None. `openspec/specs/` is empty._

## Impact

- **Navigation:** `ShellMainTabChrome`, `TransitV2RootView` (`ShellTab`), `AppShellNavigation`, `MyTrainsV2View`, `ContentView`.
- **Boards:** new Buses view; `ShellSearchView`, `ShellHomeLineFilterMenu`, `ShellUPExpressView`, `GoViewModel`.
- **Settings and analytics:** `AppSettings`, `AppAnalytics`.
- **Text:** `Localizable.xcstrings` (7 languages), App Store copy, review notes, What's New, `memory.md`.
- **Tests:** `FreeTierPaywallUITests` and `SnapshotUITests` tap the "UP Express" tab and will break without an update.
- **Live Activity:** `TripReminderLiveActivity`.
- **No change:** UP Express service, Siri intent, trip details, train Live Activities, Home Screen widgets, server.
- **Coordination:** the working tree has uncommitted edits in several of these files, so they must be committed or finished first. `search-no-autofocus-widget-spine` also edits Search, which this change leaves alone.
