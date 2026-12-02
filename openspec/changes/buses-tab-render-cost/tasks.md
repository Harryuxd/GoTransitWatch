# Tasks

## 1. Baseline

- [x] 1.1 Copy the 2026-12-02 trace findings (hang list, per-window attribution table, script) into `docs/perf/buses-tab-render-cost-2026-12.md`. Verify: the note lists each hang window with its duration and top frames, and the exact rider script used.

## 2. Stop rebuilding the date formatter

- [x] 2.1 Replace the per-call `DateFormatter` in `NearbyBusPlanner.timeFormatter()` / `date(of:)` with one shared, configured formatter used on the main actor. Verify: a unit test parses a known `yyyy-MM-dd HH:mm:ss` stop time to the same `Date` as before (America/Toronto), and `rg "DateFormatter()" Support/Transit/NearbyBusProvider.swift` shows a single construction.

## 3. Build Trip Details on demand

- [x] 3.1 Move `NearbyBus.trip(for:)` out of row/body rendering (≈ `ShellBusesView.swift` lines 1166, 1331) into the tap / navigation action; use a cheap check where a row only needs to know a trip exists. Verify: a unit test shows the trip built on tap equals the one the old code built for a fixture departure (stops, times, delay shift, endpoints), and opening a nearby bus on device shows the same Trip Details.

## 4. Sort once, outside the body

- [x] 4.1 Compute the distance-sorted route options in the Buses store/provider when nearby buses or location change, computing each distance once before sorting; `pinnedChrome` reads the stored result. Verify: a unit test confirms the ordering matches the old `sortedByDistance` for a fixture, and `sortedByDistance` is no longer called from a view body.

## 5. Stop off-screen re-renders

- [x] 5.1 Narrow the observed objects that drive `ShellBusesView.body` (move navigation/tracker/ads reads into the subviews that display them; skip location-driven recomputation while the tab isn't selected and catch up on reappearance). Verify: with Buses mounted, opening and dismissing Trip Details from Search shows no `ShellBusesView.body` frames on the main thread in a Time Profiler capture, and returning to Buses after nearby data changed shows current buses with no placeholder flash.

## 7. Same formatter fix in Search rows and Union buses

Added after the first re-profile: the remaining Trip Details hang (~45%) and the Union bus board hangs (~93%) are the same per-call `DateFormatter`.

- [x] 7.1 Share the formatter behind `ShellTripListStopData.timeString(_:format:)` (one per `AppSettings.TimeFormat`). Verify: a unit test shows the 12- and 24-hour labels are unchanged for a fixed date, and `timeString` no longer constructs a `DateFormatter`.
- [x] 7.2 Share the formatters behind `UnionBusDeparture.stopDate(_:)` and `clock(_:)`. Verify: a unit test shows a known stop time parses to the same Toronto instant and `clock` still formats `HH:mm`; `rg "DateFormatter\(\)" Services/UnionBusDepartures.swift` shows only the shared constructions.
- [x] 7.3 Give Union bus trips a duration from their departure and arrival, formatted like train trips (`AppTheme.durationLabel`: "45 min", "1hr 5 min"); a row without its timetable stops keeps no duration. Verify: a unit test for a Union bus with stops returns a non-empty duration, and the Union bus row shows it on device.

## 6. Re-profile and record

- [x] 6.1 Re-run the same scripted Instruments recording (Time Profiler + Hangs + Hitches + Points of Interest, Release build, same iPhone). Verify: Instruments reports no hang on Routes ↔ Buses switches or on Trip Details open/dismiss, and app code takes under 100 ms of the main thread during each (system sheet presentation excluded); append before/after numbers to the perf note.
- [x] 6.2 Update `memory.md` (Recent change log + Last updated) with the cause and fix. Verify: the dated entry exists.
