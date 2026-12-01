# Design

## Context

`ShellAlertsView` renders `AlertsViewModel.groupedSections(for: .all)` (Recent / Earlier) plus `PlannedClosuresStore` closures. `AlertsFilter` (All / Service / Info) still exists in the view model but no view uses it since the dark `AlertsView` was removed. Alert fields available on device: GO `Lines` tags, `Stops`, title/body text. `ServiceAlert+TripMatching` already indexes lines (tags plus line names in text) and stops; `ServiceAlert+ScopeLabel` adds `scopeRouteCodes` (numeric GO bus route tags). Closures carry a `lineCode`.

## Goals / Non-Goals

**Goals:**
- One pure, testable filter function the view calls; no per-row recomputation on every body pass.
- Classification that never hides an alert from All.

**Non-Goals:**
- Changing which alerts are fetched or pushed.
- Persisting filter choices.

## Decisions

1. **Filter state is a value type in the view, filtering lives in the view model.** `struct AlertSheetFilter { mode: .all/.trains/.buses; lineCode: String?; favouritesOnly: Bool }` held in `@State` (so it resets on open). `AlertsViewModel.groupedSections(matching:favourites:)` replaces `groupedSections(for:)`; the old `AlertsFilter` enum is deleted. Alternative: keep `AlertsFilter` and add cases. Rejected: three independent axes don't fit one enum.
2. **Classification is cached per alert revision.** `isTrainAlert` = `indexedGOLineCodes()` non-empty or any `indexedStopCodes()` is a bundled GO train station; `isBusAlert` = `scopeRouteCodes` non-empty or the title matches `Route \d+`. Computed once when `sortedAlerts` changes into a `[alertID: AlertClassification]` map, because `indexedGOLineCodes()` scans the alert text for every line name. Alternative: classify in the view per row. Rejected: it repeats the scan on every redraw.
3. **Line matching uses the indexed lines (tags + text), not tags only.** This matches the alerts riders receive as notifications ("Stouffville alert that mentions Lakeshore East" shows under both). It slightly over-includes, which is the safer side for a filter.
4. **Favourites read the same sets notifications use:** `favoriteLineCodes`, `favoriteStationCodes` (plus schedule aliases), `favoriteBusNumbers`. GT normalizes to KI as elsewhere.
5. **Filter bar UI:** a horizontally scrolling chip row pinned under `ShellSubpageHeader`: `All · Trains · Buses` segmented chips, a `Line` menu chip (GO line badges via `GOLineBadge`, hidden under Buses), and a `My favourites` toggle chip with a star. Reuses the chip styling from `BusRouteFilterMenu` so it matches the Buses board.
6. **Empty state** names the narrowest active filter ("No Kitchener alerts right now", "No bus alerts right now", "None of your favourites have alerts") with a `Show all alerts` button that resets the filter. Nothing followed + My favourites shows "You're not following any lines, stations or buses" with a button that opens Settings › Favourites.

## Risks / Trade-offs

- [Text-based line matching over-includes] → acceptable for a filter; All is always one tap away.
- [Bus alerts GO doesn't tag with a route] → the title fallback (`Route N`) catches GO's current "Bus delay – Route 19" format; untagged ones stay under All.
- [Unread dot logic] → unchanged; filtering only affects what's listed.
