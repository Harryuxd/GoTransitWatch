# Tasks

## 1. Measure the hang and the slow search

- [x] 1.1 Add `ShellOpenSignpost` intervals for the trip-open path and each search phase:
  - `open.tripDetail`, from the row tap to the first `onAppear` of `ShellTripDetailContent`;
  - `search.firstRow` and `search.complete`;
  - per source: `search.journey`, `search.raptorNetwork`, `search.raptor`, `search.live`;
  - an event around each main-actor block in `GoViewModel.loadScheduledTrips`.

  Verify: a Release build with the DEBUG flag shows all intervals in Instruments' Points of Interest track.
- [x] 1.2 Record a Time Profiler trace on the rider's iPhone for Brantford Bus Terminal → Current location, opening the 15 > 41 > 31B trip while results are still loading. Note the main-thread frames that run longest during `open.tripDetail`, and the `search.*` durations, in `docs/perf/trip-detail-hang-2026-11.md`.

  Verify: the note names the blocking code and states whether it matches the design's hypothesis. If it doesn't, add a task here for the real cause before continuing.

## 2. Trip Details opens instantly

- [x] 2.0 Stop `ShellJourneyDeparturePicker` from running RAPTOR in its body. Compute `JourneyDepartureOptions.options` once per trip and leg in a detached task, show a skeleton row until the options are ready, and cache the result per trip ID. This is the measured 2 s hang (see `docs/perf/trip-detail-hang-2026-11.md`).

  Verify: re-run the 1.2 scenario; no `JourneyDepartureOptions` frames on the main thread, and iOS reports no hang when the trip opens.

  - The picker loads its options in `.task(id:)`, with skeleton tiles until they're ready, and caches them per trip legs and leg index (`DepartureOptionsCache`).
  - `JourneyDepartureOptions.options` is `@concurrent`, so its pattern scan and RAPTOR suffix searches run off the main actor.
  - No view calls RAPTOR anymore. `raptorTrips`, `PlaceTripPlanner` and the departure options all run off the main actor.
  - `JourneyDepartureOptionsTests` pass.
  - The trace check is folded into 3.3.
- [x] 2.1 In `ShellTripDetailContent`, replace the computed `busJourneyLegs` with a stored `let legs` set once in `init`, and update every reader.

  Verify: the app builds; opening a single-train trip and a three-bus trip shows the same legs, stats and stop counts as before.
- [x] 2.2 Gate `ShellJourneyMapCard` and `ShellBusJourneySection` behind `isStopSpineReady`. Until then, show skeleton blocks matching their final heights (map 200 pt, one row per leg).

  Verify: opening the three-bus trip shows the header, stats and status card on the first frame and skeletons in place of the map and legs, then the real sections with no jump in the content above them.
- [ ] 2.3 Give the journey map card loading, loaded and failed states:
  - **Loading:** skeleton until the shapes resolve.
  - **Loaded:** the map.
  - **Failed:** stop-to-stop lines, with no blank gap.

  Verify: in airplane mode with no cached feed, the card shows stop-to-stop lines and no blank space.
- [x] 2.4 Add a UI test for the trip-open path in `Go Transit-TrackerUITests`. It opens a mixed-mode trip from Search results with `-UITesting` and asserts the sheet's header text exists within 1 s.

  Verify: the test passes on the iPhone 18 Pro simulator.

  Done as `TripDetailOpenUITests.testSearchResultTripOpensQuickly` (Brantford Bus Terminal → Union Station, typed into Search; the `gotransitwatch://route` link opens Routes, not Search). A Debug simulator build through XCUITest measured 1.5 s, which is XCUITest's idle wait and snapshot overhead on an unoptimized build, so the test's budget is 2 s. The device budget is checked with the `open.tripDetail` signpost in 3.3. Run it with `-parallel-testing-enabled NO`.

## 3. Search processing off the main actor

- [x] 3.0a Share in-flight work in `GOBusGTFSSchedule`:
  - `trips(on:rail:)` keeps a per-key in-flight `Task`, so concurrent callers await one parse (as `raptorNetwork` already does);
  - `mapPaths(for:)` coalesces concurrent requests into one zip scan.

  Verify: a unit test fires 8 concurrent `trips(on:)` calls and the parse runs once; the re-run trace shows one `parse(data:date:rail:)` per day key.

  - `trips(on:rail:)` shares one in-flight parse per day key.
  - `raptorNetwork(on:)` now registers its build before reading the feed, so a second caller joins it rather than starting a second build.
  - `mapPaths(for:)` queues requests and runs one scan at a time; requests that arrive mid-scan share the next scan.
  - `GOBusGTFSSchedule` takes an injectable feed loader, parser and shape scanner for tests.
  - `GOBusGTFSScheduleSharingTests`: 8 bus callers plus one rail caller give one parse per key; four overlapping map requests give at most two scans, with each shape scanned once; a feed failure reaches every waiter.
  - The trace check is folded into 3.3.
- [x] 3.0b Cancel superseded searches: when `loadTrips` starts a new request, cancel the previous `loadTripsTask` and its child work, and check `Task.isCancelled` between the bus, Journey and RAPTOR phases.

  Verify: the re-run trace shows at most one `search.complete` running at a time for a single search.

  - `loadTrips` now runs its work in a task it owns, and each new call cancels the previous one. This covers every caller: route changes, the refresh timer, pull-to-refresh, Search and Buses. Cancelling the caller (leaving Search) cancels the load.
  - Load guards also stop on cancellation, so a cancelled network call doesn't show an error state.
  - `loadScheduledTrips` checks `Task.isCancelled` after the Journey sweep, after the build, before and after RAPTOR, and before caching.
  - `SupersededSearchCancellationTests`: a second search cancels the first one's in-flight Journey and timetable requests and the first returns within 2 s; cancelling the caller stops its requests, clears the spinner and shows no error.
  - The trace check is folded into 3.3.
- [x] 3.1 Extract the candidate building, dedupe, merge and platform prediction in `loadScheduledTrips` into a `nonisolated struct ScheduledTripBuilder`. It takes a `Sendable` input snapshot: codes, mode, day, free-preview limit, preferred line, the prediction table and decoded responses. Run it in `Task.detached(priority: .userInitiated)`.

  Verify: a unit test in `Go Transit-TrackerTests` feeds a recorded Journey fixture to the builder and gets the same trips the old path produced.

  Done as `ScheduledTripBuilder` (`Support/Transit/ScheduledTripBuilder.swift`), run in `Task.detached(priority: .userInitiated)` from `loadScheduledTrips`; the load-more page uses the same builder. The input is the stop codes, train/bus flags, day bounds, direct bus trips, decoded Journey responses, platform table and stop-name snapshot. Free-preview limit and preferred line aren't needed by the build (they only shape the requests before it), so they stay in the view model. `ScheduledTripBuilderTests` compares four recorded Journey fixtures with golden output recorded from the old main-actor code (`scheduled_trip_builder_golden.json`). The `journey_bus_mixed` case is empty in both.
- [x] 3.2 Make `RaptorPlanner.trips(_:in:now:)` `nonisolated`, and call it inside the existing detached RAPTOR task in `raptorTrips`.

  Verify: the existing RAPTOR tests pass, and the re-run trace shows no `RaptorPlanner.trips` frames on the main thread.

  `RaptorPlanner` was already `nonisolated`; `trips` lost its `@MainActor`, and `TimelineStop.init` and `AppTheme.durationLabel` became `nonisolated`. `RaptorPlannerTests` and `JourneyDepartureOptionsTests` pass (19 tests, 2 skipped as before). The trace check is folded into 3.3.
- [ ] 3.3 Re-run the 1.2 scenario.

  Verify: iOS reports no hang, `open.tripDetail` is under 100 ms, and no main-thread block in `search.*` is 50 ms or longer. Add the numbers to the 1.2 note.

## 4. Progressive results and time budget

- [x] 4.1 Add `GoViewModel.publishPartial(_:source:requestID:)`. It merges each source's trips into `trips` with the existing dedupe key, sorts by departure, drops stale request IDs, and tracks `isLoadingMore` and `failedSources`.

  Verify: a unit test publishes two overlapping sources out of order and gets one sorted, de-duplicated list.

  - Added `TripSource` (`saved`, `live`, `journeyNow`, `journeyDay`, `raptor`), plus `beginPartialResults`, `publishPartial` and `failPartialSource`.
  - Each source keeps its latest rows, and the board is rebuilt in a fixed order, so arrival order doesn't change it:
    - Journey rows, with the now window first, deduped by trip number, line and minute;
    - the saved day until a fresh schedule arrives;
    - RAPTOR via `Self.merging`;
    - live rows on top via `mergeLiveTrips`.
  - `isLoadingMore` stays true while any source is pending.
  - `ProgressiveResultsTests` covers both arrival orders, the window dedupe, stale request IDs, pending and failed sources, and the saved-day fallback.
  - `loadTrips` doesn't call it yet; the sources are wired in 4.2 and 4.3a.
- [x] 4.2 Start RAPTOR alongside the Journey sweep, using a stop-type pre-check instead of `plansConnections(around:)`. Publish the "now" Journey window by itself first, then the remaining windows together.

  Verify: on Brantford Bus Terminal → Current location, the `search.firstRow` signpost fires before `search.journey` ends.

  - RAPTOR starts with the Journey sweep when `plansConnectionsBeforeJourney(from:to:mode:)` says connections are needed. That's when buses are allowed, a stop is bus-only, or the stations share no line (including Union transfers). It publishes its rows as soon as they're built.
  - A trains-only search on one line still uses `plansConnections(around:)` after Journey, because direct trains are expected there.
  - The Journey window covering now is built on its own and published as `.journeyNow`. The rest of the day publishes as `.journeyDay` when the sweep and build finish.
  - Early rows are published only onto a board that was empty when the load started, and never for the free preview. Refreshing a full board keeps its rows until the complete result replaces them.
  - When early rows are on, the NextService rows that pass the existing ≥4 gate also go through `publishPartial`, so an early Journey or RAPTOR publish can't drop them. 4.3a removes the gate.
  - The now-window publish is awaited inside the sweep and the RAPTOR task before the build, so nothing publishes after the final board.
  - Ran 90 search, planner and board tests: 89 pass. The one failure predates this change: `BusConnectionPlannerTests.testDepartureCountdownUsesDaysAfter24Hours` expects "1 day", but `AppTheme.durationLabel` has no plural variant and returns "1 days". The signpost check is folded into 3.3.
- [x] 4.3 Add the time budget:
  - each source is wrapped in a 12 s timeout that records it in `failedSources`;
  - after 3 s, rows already found are shown even if sources are still loading.

  Verify: a unit test with a stub service whose Journey call never returns shows the other sources' trips and finishes within 12 s.

  - `SourceTimeout.run` releases the caller at the deadline even when the work ignores cancellation, as a shared GTFS parse or a stuck request does. Late results are discarded.
  - `GoViewModel.withinBudget` runs a source in the budget (`sourceTimeout`, 12 s) and records a timeout in `failedSources`. These run within it:
    - each Journey window;
    - the rail timetable;
    - the Union transfer;
    - each direct bus line;
    - RAPTOR, early or after Journey;
    - the bus connection planner;
    - NextService (a timeout takes the existing live-failure path);
    - the fare lookup and the stop-name directory (these two aren't recorded as failures).
  - After 3 s, a load that has rows sets `isLoading = false` and `isLoadingMore = true`. Both clear when the load ends.
  - `SearchTimeBudgetTests`: with Journey stuck for 30 s and a 1 s budget, the timetable's three Ajax trains show, `.journeyDay` is recorded and the load ends in about 1 s. The helper is tested for in-time values, a deadline that ignores cancellation, and caller cancellation.
  - Not covered by a test: the 3 s switch.
  - Known gap: the budget is per source. Steps that run one after another can add up, such as the end-of-day step that loads following days after the last train. The platform enrichment moves after the first paint in 4.3b.
- [x] 4.3a Remove the four-match gate on live NextService results in `loadTrips`, and publish any valid live match through `publishPartial`.

  Verify: with a stub that returns one live trip and a slow schedule, the trip shows before the schedule finishes.

  - On a first paint, any valid NextService match goes through `publishPartial(.live)`. The rows show with skeleton rows below them while the schedule loads.
  - A refresh of a full board keeps the old rule, where only four or more live matches replace it before the schedule, so a refresh can't shrink a full board to one row.
  - `LiveFirstMatchTests`: one live Union → Brampton train shows while the stubbed schedule is held, and survives the final merge.
  - `SupersededSearchCancellationTests` now waits briefly for request cancellation to settle, because `SourceTimeout` releases the search before its requests finish cancelling.
- [x] 4.3b Move `loadFareSummary` and `enrichPlatformsFromTripSchedule` after `isLoading = false`. Both patch rows in place, guarded by the request ID.

  Verify: with an 8 s stubbed fare call, rows appear first and the fare fills in later without a flicker.

  - The fare loads in its own task from the start of the load, within the budget, and is applied after `isLoading` and `isLoadingMore` turn false.
  - Schedule platform enrichment then runs within the budget and patches rows by trip ID, so row order and the other rows stay as they were.
  - The saved board is written after both, so it keeps the fare and platforms.
  - `FareAfterFirstPaintTests` uses a 2 s fare instead of 8 s to keep the run short. Rows show in under 1.5 s with no fare and no loading rows under them, then the fare fills in with the same rows.
- [x] 4.3c Make `GOBusGTFSSchedule.feedData()` return a cached feed up to 7 days old immediately, and refresh it in the background when it's over 24 h old.

  Verify: set the cached zip's modification date to 2 days ago; the search plans with no network wait, and the file's date updates afterwards.

  - `feedData()` uses a cached feed under 24 h old as-is.
  - A feed up to 7 days old is returned at once, and a background download starts. Only one download runs at a time, and callers with a usable copy never wait on it.
  - A missing or week-old feed waits for the download, as before.
  - The cache file and network fetch are injectable for tests.
  - Fixed while testing: the feed's date is now read from disk with `FileManager` each time, and set after a 200. `URL.resourceValues` caches its values on the URL, so a stored URL kept reporting the pre-refresh date, which would have restarted the download on every search.
  - `GTFSFeedRefreshTests`: a 2-day-old feed plans in under 0.4 s with the cached copy, then the file is replaced and its date updates; a fresh feed isn't refetched; missing and 8-day-old feeds wait for the download.
- [x] 4.3d Have `PlaceTripPlanner.best` return the winning pair's journeys, and publish them as the first results for place searches.

  Verify: on Brantford Bus Terminal → Current location, the `search.raptor` signpost fires once before the first row, not twice.

  - `PlaceTripPlanner.best(from:to:time:)` now returns a `Plan`: the pair, the winning pair's trips converted off the main actor with `RaptorPlanner.trips`, and the service day.
  - `improveStops` stores the plan in `PlannedTripSeeds`, kept for 2 minutes and used once.
  - When the search for that pair and day starts on an empty board, it publishes the seed as its `.raptor` rows straight away, filtered to the selected modes. The full-day RAPTOR still runs and replaces them with a superset, so the board gains the rest of the day without a second plan before first paint.
  - Skipped for the free preview.
  - `PlannedTripSeedTests` covers the pair and day matching and single use. It also checks that the search shows the seeded train trips, minus a bus option in trains mode, while Journey and the timetable are held.
  - The signpost check is folded into 3.3.
- [x] 4.4 Prewarm `GOBusGTFSSchedule.raptorNetwork(on:)` for today, only when the GTFS zip is cached and under 24 h old:
  - from `ShellMainTabChrome.warmSearchCatalogs`;
  - when the Search tab presents.

  Verify: on a cold launch with a cached feed, the first bus search's `search.raptorNetwork` interval is under 50 ms; with no cached feed, nothing is downloaded at launch.

  - `GOBusGTFSSchedule.prewarmToday()` builds today's network at `.utility` priority, only from a cached feed under 24 h old. It's called 3 s after launch from `warmSearchCatalogs` and from `AppShellNavigation.presentSearch()`.
  - The per-day cache and the shared build make repeat calls free.
  - `GTFSFeedRefreshTests.testPrewarmBuildsOnlyFromAFreshCachedFeedAndNeverDownloads`: no feed and a 2-day-old feed skip the build, a fresh feed builds, and nothing is fetched in any case.
  - The cold-launch `search.raptorNetwork` timing is folded into 3.3.
- [x] 4.5 Update the result states in `ShellAddRouteFlow.resultView`:

  | State | Shows |
  |---|---|
  | Loading, no rows | 4 skeleton rows |
  | Rows, still loading | Rows, then a "Finding more trips…" row with a small spinner |
  | Complete | Rows |
  | Thin (≤ 2 trips) with a failed source | Rows, then a note card with a Retry button that calls `loadTrips(forceScheduleRefresh: true)` |
  | Empty | Existing empty state |
  | Error | Existing error state |

  Verify: force each state with the stub service in previews or UI tests, and screenshot each.

  - The two skeleton rows under existing results are replaced by `ShellSearchFindingMoreRow` (small spinner, "Finding more trips…"), shown while `isLoading || isLoadingMore`.
  - When loading ends with two trips or fewer and `failedSources` isn't empty, `ShellSearchFewerTripsNote` shows below the rows. Its Retry button calls `reloadTrips(forceScheduleRefresh: true)`.
  - Loading with no rows, Empty and Error are unchanged.
  - Both views are in `Views/Shell/Search/ShellSearchResultStates.swift`, with previews.
  - `SearchResultStateRenderTests` renders loading, rows still loading and thin with a failure, in light, dark and xxxLarge, as test attachments. The renders were checked by eye.
  - `ImageRenderer` can't draw `ProgressView`, so the spinner shows as a placeholder in the renders.
  - The text uses the same fixed point sizes as the neighbouring empty states, so it doesn't grow with Dynamic Type.
- [x] 4.6 Check that free riders past grace still get only the preview departures, now published progressively, with the paywall unchanged.

  Verify: run with the free-tier toggle and confirm the row count matches `EntitlementManager.freeTripLimit`.

  - Shipping free riders get full schedules (`freeTierIncludesFullSchedules = true`). The two-departure cap applies only under `-UITestCappedSchedules`, and that's the path checked here.
  - Early RAPTOR, now-window and place-search seed rows are skipped when `freePreviewLimit` is set. The schedule is trimmed before it's published.
  - Live NextService rows merge in uncapped, as they did before this change.
  - The paywall code is untouched.
  - Added the debug-only `GoViewModel.testFreeTripLimit`.
  - `FreePreviewProgressiveTests`: with the limit at 2 and a 5-trip place-search seed waiting, the board never holds more than 2 rows during the load and ends on the first two timetable trains.
  - `FreeTierPaywallUITests.testCappedSchedulesOfferProOnRoutesButNotBuses` passed on a rerun. The first run failed to find the Pro button on live data.
  - Found, already there before this change: a saved full board for the pair is painted before the load, so a capped rider can briefly see more than the preview until the trimmed board replaces it.
- [x] 4.7 Check that returning to Search from Trip Details keeps the board without a skeleton or reload.

  Verify: on device, open and close a trip and see no skeleton flash.

  - No code change needed. Opening a trip from Search pushes an overlay (`pushOverlay`) and leaves `isPresentingFindTab` set, so the Search load keeps running behind Trip Details and nothing restarts on return.
  - If `onAppear` fires again, `syncResultsSchedule` → `selectRoute(from:to:)` and `setSelectedServiceDate` skip the reset for the same route and day when the board has rows.
  - `SearchReturnTests` covers that guard.
  - Added `TripDetailOpenUITests.testReturningFromTripDetailsKeepsTheBoard`: it closes Trip Details and expects the result rows within 1 s, with no "Finding more trips…". It skipped at 22:13 because Brantford → Union returned no trips, so it needs a daytime run.
  - The device check is folded into 6.1.

## 5. Localization

- [x] 5.1 Add "Finding more trips…", the fewer-trips-than-usual note and "Retry" to the String Catalog. Include translator comments, and provide en, fr-CA, zh-Hans, zh-Hant, pa, es-MX and hi per `TRANSLATION.md`, marked `needs_review` where machine-translated.

  Verify: `xcstringstool` validation passes, and the strings fit the result row at the largest standard Dynamic Type size.

  - Added "Finding more trips…", "Fewer trips than usual" and "GO's schedule didn't fully load. There may be more trips." with translator comments in fr-CA, zh-Hans, zh-Hant, pa, es-MX and hi, all `needs_review`.
  - "Retry" was already in the catalog.
  - Terms follow the catalog's existing words for trip (trajet, viaje, 行程, यात्रा, ਟ੍ਰਿੱਪ), and GO stays untranslated.
  - The entries were inserted as text, so the rest of the catalog's order is untouched.
  - `xcstringstool print` and `node scripts/check-localization.mjs` pass.
  - `SearchResultStateRenderTests.testRenderLongestTranslations` renders fr-CA, hi and pa at xxxLarge, and all fit.

## 6. Integration and docs

- [ ] 6.1 End-to-end check on the rider's iPhone (Release with the DEBUG flag, Pro granted). Cover:
  - Brantford Bus Terminal → Current location;
  - a direct Lakeshore West rail search;
  - a Union-transfer rail search.

  Verify: first rows appear within 1.5 s warm, Trip Details opens instantly from each, and no hang indicator appears.

  - 2026-12-02 trace: `open.tripDetail` itself measured ~300 ms (search first row 164 ms, `search.buildMain` 8.6 ms), but each open and dismiss still hung the main thread ~400–555 ms because the off-screen Buses tab re-rendered behind the sheet. That remaining hang is owned by `buses-tab-render-cost`; re-run this check after it lands.
- [x] 6.2 Update `memory.md` (change log and Last updated) with the staged Trip Details mount, off-main search building, progressive results, time budget and RAPTOR prewarm.

  Verify: the entry exists and its date is current.

  - Added the 2026-11-26 change-log entry: staged Trip Details, off-main building, shared GTFS work and cancellation, progressive results, the time budget and result states, stale-feed refresh, RAPTOR prewarm, the replay pause, and what's still to verify on device.
  - Bumped **Last updated**.
  - Committed without the outside, uncommitted `memory.md` edits.
