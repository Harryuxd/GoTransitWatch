# Design

## Context

See proposal.md for the symptoms. These findings come from reading the code; nothing here has been profiled on device yet.

**Trip Details**
- `ShellTripDetailView` is presented directly by `AppShellNavigationModel.presentTripDetail`.
- `ShellTripDetailContent.init` builds a `TripDetailViewModel` and calls `TripDetailJourney.legs(…)`.
- In `body`, the computed `busJourneyLegs` re-runs `TripDetailJourney.legs` every time it is read: about 15 reads per render, each doing a `BusJourneyLegStore` lookup and building a save ID.
- `ShellJourneyMapCard` and `ShellBusJourneySection` mount in the first frame for bus and mixed trips. They aren't gated like the stop spine and alternates, which are already staged via `isStopSpineReady`, `isSupplementalReady` and `isAlternatesReady`.

**Search**
- `GoViewModel` is `@MainActor`.
- In `loadScheduledTrips`, everything after the network calls runs on the main actor:
  - decoding hops off via `Task.detached`;
  - candidate building, dedupe, merging and platform prediction loop over every window's journeys and stay on main.
- `RaptorPlanner.trips(_:in:)` is `@MainActor`.
- A tap that lands while this runs waits behind it. This is the leading hypothesis for the 9 s hang, and the first task proves or disproves it.

**Search order**
- In `loadScheduledTrips`, RAPTOR (`raptorTrips`) only runs after the 12-window Journey sweep and the rail timetable finish.
- The first RAPTOR run per service day also parses the ~15 MB bus GTFS zip (`GOBusGTFSSchedule.raptorNetwork`).
- For bus and transfer corridors, Journey often returns nothing useful, so the rider waits for the sweep, then the parse, then RAPTOR. That fits the "10 s for one trip" report.

**Already in place**
- First paint: `loadScheduledTripsForFirstPaint` paints scheduled trips if the board is empty.
- Live NextService paints at four or more matches.
- Bus lines, stop names and the Journey sweep already run concurrently (the earlier perf pass).

## Goals / Non-Goals

**Goals:**
- No main-actor work of 50 ms or more on the trip-open or search paths.
- One staged-mount pattern for every Trip Details section.
- Search publishes partial results through one merge path, so rows never flicker or duplicate.
- Measurable: signposts for open and search phases, visible in Instruments' Points of Interest track.

**Non-Goals:**
- Changing RAPTOR's algorithm or which itineraries it keeps.
- Server-side Journey caching.
- Redesigning Trip Details' layout. Skeletons match the existing section shapes.

## Decisions

**1. Measure first, with signposts already in the codebase.**
- Add `ShellOpenSignpost` intervals:
  - `open.tripDetail` (tap → first `onAppear` of the content);
  - `search.firstRow`;
  - `search.complete`;
  - one interval per source (`search.journey`, `search.raptor`, `search.raptorNetwork`, `search.live`).
- Also add an `OSSignposter` event around each main-actor block in `loadScheduledTrips`.
- Reproduce on the rider's phone with Brantford Bus Terminal → Current location, and record a Time Profiler trace. Time Profiler saved reliably on this device; Animation Hitches did not.
- This confirms which block causes the hang before code moves. The rest of the plan holds either way, because each step removes main-actor work that is on the path today.

**2. Trip Details: compute once, then stage.**
- `ShellTripDetailContent` stores `legs` (`[JourneyLeg]?`) as a `let` set in `init`, replacing the computed `busJourneyLegs`. A leg change already rebuilds the view through `.id(revision)`, so the cached value can't go stale.
- `ShellJourneyMapCard` and `ShellBusJourneySection` mount behind the existing `isStopSpineReady` gate. Before that, they show `TripDetailLoadingSkeleton`-style blocks sized to the final section.
- A sheet-level `ShellPresentedContent` wrapper was rejected: it would hide the header the rider already knows. Staging inside the view keeps the header in the first frame.

**3. Move search post-processing off the main actor.**
- Extract the candidate and merge work in `loadScheduledTrips` into a `nonisolated struct ScheduledTripBuilder`.
  - Its input is a `Sendable` snapshot: station codes, mode, service day, free-preview limit, preferred line, the platform-prediction table and decoded responses.
  - It returns `[GoTrip]`.
  - It runs via `Task.detached(priority: .userInitiated)`.
- Make `RaptorPlanner.trips(_:in:)` `nonisolated`, and call it inside the existing detached RAPTOR task.
- The main actor only assigns the results.
- Rejected alternative: making all of `GoViewModel` non-main. That's too wide, because its `@Published` state drives SwiftUI.

**4. Run sources concurrently and publish through one merge path.**
- `loadScheduledTrips` starts Journey windows, rail timetable, bus lines and RAPTOR together. RAPTOR's eligibility check (`plansConnections(around:)`) currently needs the Journey result. Replace it with a pre-check on stop types (bus-only stop, different lines, or Union transfer) that needs no Journey result.
- RAPTOR still runs when the corridor turns out to have direct Journey trips. `Self.merging` already prefers Journey trips on key collisions, so the result is unchanged and only arrives sooner.
- Each source's results go to `GoViewModel.publishPartial(_:source:requestID:)`, which:
  - merges into `trips` with the existing dedupe key,
  - sorts by departure,
  - ignores stale request IDs,
  - leaves `isLoadingMore = true` until every source is done or timed out.
- The Journey "now" window goes first so near-term trips land early. The other 11 windows publish together when they finish, which avoids 11 re-renders.

**5. Prewarm the RAPTOR network.**
- Call `GOBusGTFSSchedule.shared.raptorNetwork(on: today)` at `.utility` priority:
  - from `ShellMainTabChrome.warmSearchCatalogs` (3 s after launch);
  - again when the Search tab presents.
- Only when the GTFS zip is already cached and under 24 h old. Prewarm never downloads.
- The actor already dedupes concurrent builds (`raptorBuilds`).

**5b. Stale-while-revalidate for the GTFS feed.**
- `GOBusGTFSSchedule.feedData()` returns the cached zip immediately when it is under 7 days old. If it's over 24 h old, it also starts a background refresh, deduped through the existing `download` task.
- A refreshed feed replaces the file. The per-day RAPTOR network is rebuilt only on the next day key, or by prewarm after the refresh, so a search in progress never swaps networks.
- Only "no cached feed" or "older than 7 days" waits, and that wait counts against the 12 s budget.

**5c. Show any live match; enrich in the background.**
- Drop the `parsedLiveTrips.count >= 4` gate in `loadTrips`. Valid live trips go through `publishPartial` like every other source.
- The comment above that gate explains why it was added: a single row made the board look complete. The "Finding more trips…" row solves that.
- Run `loadFareSummary` and `enrichPlatformsFromTripSchedule` after `isLoading` turns false. Each patches `trips` in place, guarded by the request ID.

**5d. Reuse place-planning results.**
- `PlaceTripPlanner.best(in:from:to:at:arriveBy:)` already computes RAPTOR journeys for every pair. It now also returns the winning pair's journeys.
- The place search path converts them with `RaptorPlanner.trips` (off main, per Decision 3) and publishes them as the first source.
- The normal stop-to-stop load still runs, to add Journey and live data, but it no longer re-plans before first paint.

**6. Time budget.**
- Wrap each source in `withTimeout(12 s)`. A timeout is treated as "no results" and recorded in a `failedSources` set.
- A 3 s timer flips `isLoading` off if any rows exist, so the skeleton becomes rows plus "Finding more trips…".
- The final state applies the "fewer than usual" note when `trips.count <= 2 && !failedSources.isEmpty`.
- Retry calls `loadTrips(forceScheduleRefresh: true)`.

**7. UI states in `ShellAddRouteFlow.resultView`.**

| State | Shown |
|---|---|
| Loading with no rows | 4 skeleton rows (as today) |
| Rows, still loading | rows, then a "Finding more trips…" row with a small spinner (replaces today's two trailing skeleton rows) |
| Complete | rows |
| Thin and partial failure | rows, then a note card with a Retry button |
| Empty | existing empty state |
| Error | existing error state |

## Risks / Trade-offs

- **Partial publishing could show a slower itinerary first, then reorder.** Merge is sorted by departure and keyed, so rows only get inserted, never moved for the same trip. Within one source, publishing is all-or-nothing.
- **RAPTOR on direct rail corridors adds CPU on every search.** The pre-check limits it to bus, mixed and Union-transfer corridors, and its own docs measure the search at ≤ 25 ms for a whole day.
- **Moving the builder off main needs `Sendable` inputs.** Platform predictions and stop-name lookups read main-actor caches today. Snapshot those dictionaries before detaching; they're small.
- **The 12 s cutoff could drop a slow but valid source.** Late results are ignored for that search, but pull-to-refresh and Retry re-run every source.
- **Prewarming uses about 1 s of utility CPU after launch.** It only runs with a cached feed, is deduped, and the network is already cached per day.
- **The hang hypothesis could be wrong.** Task 1 measures first. If the trace points elsewhere, Decision 2's staging still removes first-frame work, and the trace's real culprit gets its own task.

## Migration Plan

No data or API migration.
- Ship behind no flag: each step is independently safe.
- Rollback is a revert of the individual commits.
- Verify on the rider's iPhone with the same Brantford search before TestFlight.
