# Proposal

## Why

On a rider's iPhone (2026-11-26), opening a bus itinerary from Search froze the app for more than 9000 ms before Trip Details appeared. The trip was Brantford Bus Terminal → Current location on route 15 > 41 > 31B. iOS's hang indicator showed the freeze, so the main thread was blocked, not just waiting on the network.

The same rider also sees bus and transfer searches take about 10 s and then return a single trip. Both make the app feel broken. Bus and transfer trips are exactly what GO's own feeds handle worst, so this is where the app should feel fastest.

## What Changes

**Trip Details opens instantly**
- The sheet presents on the tap's frame.
- The header (from, to, times, line badges), stats and status card draw from the trip already in hand.
- The journey map, the leg-by-leg itinerary, alerts and alternates appear in stages behind skeletons. None of them may block the presentation.
- The itinerary legs are computed once per trip, not on every body pass. Today the view looks them up about 15 times per render.

**Search work stays off the main thread**
- The heavy post-processing in `GoViewModel.loadScheduledTrips` runs off the main actor:
  - parsing and merging the Journey itinerary,
  - platform prediction,
  - RAPTOR trip assembly.
- The main actor only publishes finished rows, so a tap is never queued behind a search.

**Search results load progressively**
- The board shows the first trips from the fastest source: cached day, live NextService, the "now" Journey window, or RAPTOR. It doesn't wait for the 12-window day sweep.
- The rest of the day fills in underneath, with a "Finding more trips…" row at the bottom.

**Any valid live match shows right away**
- Live departures (NextService) currently paint early only with four or more matches. A single valid trip waits for the schedule search.
- Any valid match now publishes immediately, with "Finding more trips…" below it.

**Fares and platforms update in the background**
- Today the board stays in its loading state until the fare lookup and the platform enrichment finish.
- Both now update rows in place after the trips are shown.

**Address searches plan once**
- Place-to-place searches rank every origin/destination stop pair with a full RAPTOR search, keep only the winning stop codes, then plan that pair again.
- The winning pair's itineraries are now reused as the first results.

**A stale GTFS feed is used, then refreshed**
- Once the cached bus feed is over 24 h old, a search waits on a network check of up to 30 s before planning.
- Searches now plan with the cached feed straight away. The feed refreshes in the background, and a feed is never used if it's more than 7 days old.

**RAPTOR runs early for bus and transfer trips**
- The local GTFS planner (RAPTOR) starts at the same time as the Journey sweep, not after it.
- Its network for today is pre-built at idle after launch and when the Search tab opens, so the 15 MB feed parse isn't on the critical path.

**Searches have a time budget**
- No single slow source holds the board.
- After 3 s the rows found so far are shown.
- A source that never answers ends its search at 12 s. If the board still has only one or two trips, a message says GO's feed returned fewer trips than usual and offers a retry.

**Measurement**
- Signposts on "tap → Trip Details first frame" and "search → first row / last row" let regressions be measured on device.
- Targets: Trip Details first frame under 100 ms, first search rows under 1.5 s on a warm cache.

## Capabilities

### New Capabilities
- `trip-detail-presentation`: How Trip Details opens from any list (Search, Routes, My Trips, Union):
  - instant presentation;
  - staged sections with skeletons;
  - no main-thread blocking work on open.
- `route-search-results`: How Search results load:
  - which sources run and in what order;
  - progressive publishing;
  - the time budget and the "fewer trips than usual" state.

### Modified Capabilities
- None. No main specs exist yet under `openspec/specs/`, and the in-flight `route-search-flow` delta only covers search-field focus.

## Impact

**Code**
- `Views/Shell/ShellTripDetailView.swift`: init, section gating, `busJourneyLegs` caching.
- `Views/Shell/ShellJourneyMapCard.swift` and `Views/Shell/ShellBusJourneySection.swift`: staged mount.
- `ViewModels/ViewModels.swift`:
  - `GoViewModel.loadTrips`, `loadScheduledTrips` and `raptorTrips`;
  - candidate processing moved into a `nonisolated` builder.
- `Services/GOBusGTFSSchedule.swift`: network prewarm.
- `Support/Transit/RaptorPlanner.swift`: `trips(_:in:)` becomes non-main.
- `Views/Shell/ShellAddRouteFlow.swift`: progressive result rows and the "fewer trips" state.
- `Views/Shell/ShellPresentedContent.swift`: signposts.

**Gating**
- Trip Details stays free.
- The full-day board stays Pro. Free riders still get the next-departure preview, now also shown progressively.
- No change to the paywall.

**Data**
- No new network endpoints.
- Prewarming RAPTOR reuses the already-cached GTFS zip and never downloads at launch.

**Out of scope**
- Server-side caching of Journey results.
- Changing which RAPTOR itineraries are shown.
- The Routes tab board, which already paints from cache.
