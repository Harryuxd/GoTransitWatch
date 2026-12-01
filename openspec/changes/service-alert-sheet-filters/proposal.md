# Proposal

## Why

The Service alerts sheet lists every GO alert in one feed: 75 on 2026-11-29, most of them bus delays. A rider who only takes the Kitchener line has to scroll past bus and other-line alerts to find theirs. The other boards in the app (Buses route menu, Trips line pills) already let riders narrow what they see; the alerts sheet doesn't.

## What Changes

- Add a filter bar to the Service alerts sheet (`ShellAlertsView`) with three filters, chosen by the user:
  - **Trains / Buses**: All, Trains or Buses.
  - **By GO line**: one GO line (Lakeshore West, Kitchener, …, UP Express), shown when Trains or All is selected.
  - **My favourites**: only alerts on the lines, stations and bus routes the rider follows.
- Filters combine (for example Trains + Kitchener + My favourites).
- Planned closures follow the same filters (they are train-line closures, so Buses hides them).
- An empty state per filter ("No Kitchener alerts right now") with a way back to All.
- Filters reset to All each time the sheet opens, so a filter never hides a new alert the rider didn't know to look for.
- Free for everyone, like the alerts sheet itself.

Out of scope: filtering notifications (what gets pushed), per-station filter chips, and the unread badge count (it keeps counting every alert).

## Capabilities

### New Capabilities
- `service-alert-filters`: how riders narrow the Service alerts sheet by mode, GO line and their favourites, and how alerts and planned closures are classified for those filters.

### Modified Capabilities
<!-- None: the alerts sheet has no existing spec. -->

## Impact

- App only; no server change.
- `Views/Shell/ShellAlertsView.swift` (filter bar, filtered sections, empty states).
- `AlertsViewModel` in `ViewModels/ViewModels.swift`: filtering by mode/line/favourites; the unused `AlertsFilter` (All/Service/Info) enum is replaced.
- Alert classification reuses `ServiceAlert.indexedGOLineCodes()`, `indexedStopCodes()` and `scopeRouteCodes` (`ServiceAlert+ScopeLabel.swift`).
- Favourites come from `AppSettings.favoriteLineCodes`, `favoriteStationCodes` and `favoriteBusNumbers`.
- New strings in `Localizable.xcstrings` (7 locales); line names stay untranslated.
- `memory.md` change log.
