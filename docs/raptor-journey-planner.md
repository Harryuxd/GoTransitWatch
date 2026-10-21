# On-device RAPTOR journey planner (prototype)

Branch `feat/raptor-planner`, 2026-10-21. Not wired into search yet.

- Code: `Go Transit-Tracker/Support/Transit/RaptorPlanner.swift`
- Tests: `Go Transit-TrackerTests/RaptorPlannerTests.swift`

## Why

`/Schedule/Journey` returns nothing for many cross-line rail pairs (King City → Brampton)
and for every train + bus combination (Aldershot → Square One). Apple's MapKit only gives
transit ETAs, so it can't plan these either. Transit apps solve this with RAPTOR or the
Connection Scan Algorithm over the agency's GTFS. GO's network is small enough for a phone:
on a weekday, about 1,800 trips, 885 stops, 245 stop patterns and 33k stop events.

## What it does

- **Data.** It parses the same GO GTFS zip that `GOBusGTFSSchedule` already downloads and
  caches. One network holds both rail (`route_type` 2) and bus (`route_type` 3) for one
  Toronto service day.
  - It adds the previous day's trips that run past midnight, with times shifted by that
    day's real length, so DST nights are handled.
  - It honours `pickup_type` and `drop_off_type`, and drops timing points that forbid both,
    as the current parser does.
- **Algorithm.** rRAPTOR (the range-query form of RAPTOR from the 2012 paper):
  - It scans departures from latest to earliest and keeps labels between scans.
  - It runs up to 3 rounds, so at most 2 transfers.
  - It returns the Pareto set over (later departure, earlier arrival, fewer transfers).
    Copies that just leave earlier for the same arrival are dropped.
- **Transfers.**

  | Kind | Minimum |
  |---|---|
  | Same stop, bus ↔ bus | 3 min (BusConnectionPlanner) |
  | Same stop, train ↔ train at Union | 10 min (`RailTransferPlanner.minimumTransferBuffer`, duplicated as `Rules.unionRailChange` because that planner is not committed yet) |
  | Same stop, train ↔ train elsewhere | 5 min |
  | Station ↔ GO bus bay ≤ 150 m (e.g. `AL`↔`00180`, `BR`↔`00221`, `OA`↔`00137`) | 5 min |
  | Same-named bus stops ≤ 150 m (Square One `00132`/`00133`, Bramalea bays) | 3 min |
  | GTFS `transfers.txt` (`UN`↔`02300`) | 300 s from the feed |
  | `BusConnectionPlanner.walkingTransfers` (Hamilton 15 → 16 → 40C walks) | 8 / 5 min |

- **Endpoints.** The search treats an origin or destination code as a group: the station
  plus its co-located bus bays, or a terminal's direction-specific codes. This replaces
  `BusConnectionPlanner.busEndpoint` and its special case for Square One.
- **Output.** The same `GoViewModel.GoTrip` and `journeyLegs` shape both current planners
  return: one `JourneyLeg` per vehicle, with intermediate stops and a merged timeline.
  Walks show up as a change of board stop between legs, as they do now.

[planarnetwork/raptor](https://github.com/planarnetwork/raptor) (TypeScript) uses the same
approach: interchange times, pickup and set-down rules, multi-day trips, and station groups,
with multi-criteria filtering applied after the search. It has no licence file, so it was
used only as a reference. No code was copied.

## Measurements

Measured on the iPhone 17 simulator (iOS 27, Apple-silicon Mac) against the live feed of
2026-10-21 (14.6 MB zip, 61 MB `stop_times.txt`). The benchmark is
`RaptorPlannerTests.testFullFeedTimingsAndMemory`, which needs
`TEST_RUNNER_RAPTOR_GTFS_ZIP` set or the app's cached zip.

| | Optimised (`-O`, whole-module) | Debug |
|---|---|---|
| Parse zip → network (unzip, rail + bus, 2 service days) | **744 ms** | 10.6 s |
| KC → BR, whole day (20 options) | 3.5 ms | 49 ms |
| AL → 00132, whole day (72 options) | 6.4 ms | 122 ms |
| 02617 → 00132, whole day (21 options) | 0.9 ms | 20 ms |
| OS → KI, whole day (45 options) | 15 ms | 233 ms |
| UN → NI, whole day (20 options) | 23 ms | 495 ms |
| KC → BR, 07:00–09:00 window | 0.2 ms | 5 ms |
| Memory footprint after parse | +1.5 MB | +4.2 MB |

- Parse time includes unzipping. The memory figure is what the network keeps after parsing;
  the parse's peak was not measured (it reads `trips.txt` as one String and memory-maps
  `stop_times.txt`). For comparison, `BusConnectionPlanner` makes several network calls per
  search, and the existing GTFS bus fallback parses the same zip.
- Debug is about 15× slower because of the byte-level `stop_times` loop and the scan's array
  bounds checks.

Sample itineraries (06:00–10:00), checked by hand against the timetable:

- KC 07:57 → BR 09:28: Barrie 6808 to Union, then Kitchener 3859. It keeps the 10-minute
  change at Union.
- KC 06:17 → BR 08:45: Barrie 6606, then Kitchener 3207 to Bramalea, then bus 31B from the
  `02728` bay to the Brampton bus terminal `00221`.
- AL 06:33 → 00132 07:52: Lakeshore West 1856 to Oakville, then bus 56 from the `00137` bus
  loop.
- 02617 17:26 on the 2026-10-12 holiday fixture: 15 → 16 → 40C arriving 19:10, the same as
  GO's website and `BusConnectionPlanner`, and 15 → 47 arriving 19:15. Both are kept as
  Pareto options.

## Comparison

| | RailTransferPlanner | BusConnectionPlanner | RaptorPlanner |
|---|---|---|---|
| Modes | train ↔ train | bus ↔ bus | any mix |
| Transfer points | Union only | 16 fixed hubs, 2 walks | every stop, plus footpaths |
| Max legs | 2 | 3 | 3 (configurable) |
| Data | 2 `/Schedule/Line` calls | `/Stop/Destinations` and `/Schedule/Line` fan-out (dozens of calls), GTFS on failure | one cached GTFS zip |
| Optimality | earliest connection per first train | DFS, best per first trip, then a dominance filter | exact Pareto (departure × arrival × transfers) |
| Cost per search | network latency | network latency plus a DFS that has caused hangs (build 148) | ≤ 25 ms after a ~0.75 s parse per day |
| Real-time | via trip numbers later | same | same: trip numbers come from `trip_id` suffixes |

## Gaps before shipping

1. **Too many options.** AL → 00132 shows 07:33 → 08:52 with one change next to
   07:33 → 08:50 with two. Both are Pareto-optimal, but a list shouldn't show both. Add a
   slack rule: an extra transfer has to save at least 5 to 10 minutes. Apply it in `pareto`.
2. **Station ↔ bus bay radius.** 150 m misses Kipling (`KP`↔`02778`, 223 m) and the outer
   Centennial bays (190–360 m). Replace the radius with a short explicit list, or verify a
   250 m radius.
3. **Display data.** `isMajor` is false everywhere. GTFS has no major-stop flag, which is
   also true of the current GTFS fallback; take it from `GOStation` for rail. Rail
   `lineName` is GTFS `route_long_name` ("Kitchener"), not `GOLine.find(code:)?.name`,
   which keeps the planner free of main-actor types.
4. **Label reuse.** A journey whose reused labels no longer meet the change time is
   dropped, not repaired. The tests never hit this; a shadow comparison (below) would show
   how often it happens.
5. **Not covered.** UP Express is a separate feed and is not included. There are no
   fare-aware choices.

## Recommended switch-over

1. **Share one parse.** Have `GOBusGTFSSchedule` cache one `RaptorPlanner.Network` per
   service day: build it off-main in its existing `Task.detached` and keep up to 3 days, as
   `byDate` does. Later, derive the `BusRouteTrip` fallback from the same parse, so the
   61 MB `stop_times.txt` is read once.
2. **Shadow mode in one TestFlight build.** In `GoViewModel.loadScheduledTrips`, wherever
   `RailTransferPlanner.load` or `BusConnectionPlanner.load` runs, also run RAPTOR off-main.
   Log the differences in departures, arrivals and legs in DEBUG, and show nothing new.
3. **Replace the fallbacks.** When Journey has no direct train for the pair, take RAPTOR's
   result instead of the two planners. Keep Journey first for direct trips: it carries
   platforms, accessibility and live status. Merge on `departDate`, the same way the code
   merges now.
4. **Delete the special cases.** Remove `RailTransferPlanner` (do not ship it in 1.x if
   RAPTOR is ready first), `BusConnectionPlanner.plan`/`load`/`hubs`/`busEndpoint`, and the
   Square One special case. Keep `removingDominatedConnections` only if the slack rule
   lives elsewhere.
5. **Later.** Use RAPTOR for the Find Route flow, run per-leg real-time through the
   existing trip-number lookups, and run a second pass with live delays to drop missed
   connections.
