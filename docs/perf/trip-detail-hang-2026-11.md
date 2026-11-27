# Trip Details hang and slow bus search: measurement (2026-11-26)

Release build with the DEBUG flag, on an iPhone 15 Pro running iOS 27.2.1, recorded with the Time Profiler and Points of Interest instruments (75 s, `hang3.trace`).

Scenario: Search, Brantford Bus Terminal → Current location, then open the 15 > 41 > 31B trip while results load. The reverse direction (Current location → Brantford) was fast in the rider's test.

## Signposts

| Interval | Duration |
|---|---|
| Launch search (cached corridor): `search.complete` | 0.58 s (first row 2 ms) |
| Brantford search: `search.complete`, 4 overlapping loads | 14.5–16.4 s each |
| `search.live` | 0.16–0.23 s (one load at 9.5 s) |
| `search.journey`, all 12 windows | 0.19–0.27 s |
| `search.buildMain` (from the Journey sweep's end to Journey's own trips, awaits included) | 14.0–16.0 s |
| `search.raptorNetwork` (cached) | < 0.5 ms |
| `search.raptor` | 61 ms |
| `open.tripDetail` | 245 ms, followed by a **2.01 s severe hang** on the main thread |

## What blocked the main thread when the trip opened (2.0 s hang)

- 950 of 1,367 main-thread samples are in `ShellJourneyDeparturePicker.body`, which calls `JourneyDepartureOptions.options(in:legs:index:now:)`.
- That function runs `RaptorPlanner.journeys`, a full RAPTOR search, synchronously inside a SwiftUI body.
- **This matches the design's staging and off-main hypothesis only in spirit.** The culprit is the departure picker in Trip Details, not the search's post-processing.

## Why the Brantford search took 15 s

- The main thread was idle: 1,803 of 1,838 samples were in the run loop.
- Five background threads were busy for the whole window:
  - 7,881 samples in `GOBusGTFSSchedule.trips(on:rail:)` → `parse(data:date:rail:)`, a full parse of the 15 MB bus GTFS zip;
  - 5,572 samples in `GOBusGTFSSchedule.mapPaths(for:)` → `GOBusMapGeometry.paths(data:requests:)`, which also scans the whole zip for the result map's road shapes.
- `trips(on:)` caches *finished* parses but doesn't share an in-flight one. Every concurrent caller starts its own parse: each bus line in `loadDirectBusTrips`, the rail GTFS timetable, and each overlapping search.
- The earlier perf change that loads bus lines concurrently made this worse: N lines now means N simultaneous parses.
- Four `loadTrips` ran at once for one search. Superseded loads are ignored by request ID, but they keep running and keep parsing.
- Brantford Bus Terminal is served by many bus lines, so the search starts with many `trips(on:)` calls. Current location → Brantford goes through the place planner (RAPTOR on an already-built network), which explains why one direction is fast and the other slow.

## Follow-ups added to tasks.md

- **2.0** Move `JourneyDepartureOptions.options` off the main thread, cached per trip.
- **3.0a** Share in-flight parses in `GOBusGTFSSchedule.trips(on:)` and `mapPaths`.
- **3.0b** Cancel superseded `loadTrips` work.
