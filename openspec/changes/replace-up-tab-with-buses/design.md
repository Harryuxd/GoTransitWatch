# Design

## Context

See proposal.md for motivation.

- `ShellTab.upExpress` is a plan tab driven by `isPresentingUPExpressTab`. The iOS 18 and iOS 17 tab views each declare it.
- `ShellSearchView` (Routes) forces `.trains` and filters out bus and mixed trips. `GoViewModel` already supports `.buses`, which includes bus-and-train trips.
- `ShellStopSearchSheet` takes a service mode, but no caller constructs it today.
- `ShellUPExpressView` owns its header, stations and `UPExpressViewModel`, which uses a separate GTFS feed. Pearson is not in the GO rail catalog.
- `EntitlementManager.freeTripLimit` is nil for everyone while `freeTierIncludesFullSchedules` is true. `memory.md` still describes the older two-trip cap.
- `ShellDepartureAdRow` uses the shared `.departures` pool of three ads. AdMob loses tracking if one ad is in two views.
- `.shellOpenUPExpress` has an observer, but nothing in the repo posts it.

## Goals / Non-Goals

**Goals:** reuse the bus planner, row, ad and UP boards; keep train behaviour unchanged.

**Non-Goals:** merging UP Express into the GO planner, or restructuring Routes.

## Decisions

**1. Replace `ShellTab.upExpress` with `ShellTab.buses`.** `isPresentingUPExpressTab` becomes `isPresentingBusesTab`, with `presentBuses()`. Removing the old case lets the compiler find every use. *Alternative:* keep the name and swap content; rejected as misleading.

**2. New `ShellBusesView` with its own `GoViewModel` in `.buses`.** *Alternative:* add a mode to `ShellSearchView`; rejected because it holds the train-only alignment, favourites, spotlight tour and location auto-switch. The existing Upcoming section is private and train-filtered, so Buses gets its own section built from the shared row components.

**3. From/To open `ShellStopSearchSheet(mode: .buses)`.** Stops are too many for the menus Routes uses.

**4. Own storage.** New `lastBusFromStopCode` / `lastBusToStopCode` settings, resolved through the stop catalog with a transient-station fallback. Sharing the train keys would overwrite the Routes pair.

**5. Free access is a property of the view model.** Add `ignoresFreeTripLimit` (default false) to `GoViewModel`, read at both `freeTripLimit` checks, and set it for Buses. This holds if `freeTierIncludesFullSchedules` is ever turned off. The shared full-day cache key includes the mode, so full bus days don't reach train boards. Buses passes the date picker `isLocked: false`; the global `.datePicker` entitlement does not change.

**6. Reuse the `.departures` ads placement.** No new ad unit. Before shipping, check that two tabs kept alive by `TabView` don't hold the same ad. If they do, show ad rows only while Buses is the selected tab.

**7. UP Express is an embedded board in Routes.** `AppShellNavigationModel.isShowingUPExpressInRoutes` (not saved) picks the content. `ShellUPExpressView` takes a line-menu slot and an `isActive` value instead of reading the tab flag. `ShellHomeLineFilterMenu` gets an optional `onSelectUPExpress`; when nil (Union) the entry is absent. *Alternative:* put Pearson in the GO From/To pickers; rejected because UP uses different feeds, stops and fares, and the catalog excludes Pearson on purpose.

**8. Entry points.** `presentUPExpress()` becomes `presentSearch()` plus the flag, so the `.shellOpenUPExpress` observer keeps working. `openRoute`, favourites and line picks clear the flag.

**9. Analytics.** Add `Screen.buses` (`buses_screen`), `TripDetailSource.buses` and `busPairChosen`, with no properties. Keep `up_express_screen`, logged on entering the UP board. It now means "chosen in Routes", so before and after counts are not like for like. Mask stop fields and the map with `.postHogMask()`.

**10. Prewarm.** Stop prewarming the UP model after launch, since it is no longer a tab. Load the UP board when chosen, behind its existing skeleton.

**11. Lock Screen leave time uses short units on one line.** The card is already about 155 of the 160 points iOS allows, so a second line would be clipped. It reuses the Island countdown ("1h 58m"), which ticks between pushes. *Alternative:* wrap to a second line; rejected for height.

**12. Island trailing side: gate, else time left.** Product decision: a known gate still wins. Buses without journey legs already show the countdown on the leading side, so they show the route instead of repeating it.

## Risks / Trade-offs

- [Bus demand unproven] → Measure Buses for 3–4 weeks against UP's 9 of 150 riders returning on a second day. With this few riders, look for a wide gap.
- [Airport riders can't find UP Express] → What's New note; watch `up_express_screen`.
- [First Buses visit is empty] → Clear prompt that opens the stop search.
- [More Journey API calls] → Load only when the tab is selected and a pair is set; stop refreshing when hidden.
- [Free buses weaken Pro's Search planner] → Accepted by the product decision. Search gating is unchanged.
- [Conflicts with uncommitted edits] → Land or commit those first.

## Migration Plan

Ship in one release with What's New. There is no data migration: the UP tab selection was never saved. Roll back by reverting; the unused bus settings are harmless.
