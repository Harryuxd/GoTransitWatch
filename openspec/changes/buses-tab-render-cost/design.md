# Design

## Context

See proposal.md — Why. Trace evidence: `/tmp/go-profile.trace` (2026-12-02), to be copied into `docs/perf/` as part of this change. `ShellBusesView` is kept alive by the shell's `TabView` and observes `AppShellNavigationModel`, `AppSettings`, `EntitlementManager`, `TrainTrackingManager.shared`, `AdsManager.shared`, `LocationManager`, `NearbyBusProvider` and its `Store`. Any publish from these re-evaluates its body, which calls `sortedByDistance` (in `pinnedChrome`) and `NearbyBus.trip(for:)` (≈ lines 1166, 1331). `trip(for:)` parses every stop time through `NearbyBusPlanner.date(of:)`, and each call constructs a new `DateFormatter`.

## Goals / Non-Goals

**Goals**
- Remove the per-call `DateFormatter`, the eager Trip Details construction and the in-body sort from the Buses render path.
- Stop off-screen re-renders driven by state Buses doesn't show.
- Verify with the same Instruments script before and after.

**Non-Goals**
- Changing Buses UI, data, refresh cadence or network calls.
- The launch-time first-frame cost (≈0.3 s, date picker / row layout) — separate, smaller.
- Search pipeline and builder placement (measured healthy).

## Decisions

- **Shared formatter first, then parse-once if needed.** A single static, configured `DateFormatter` (POSIX locale, America/Toronto, fixed format) removes the construction cost, the largest share. Formatter reads are only from the main actor here; if parsing is ever moved off-main, switch to parsing the stop times once when the feed decodes (store `Date` on the model) rather than sharing a formatter across threads. _Alternative:_ `Date.ParseStrategy` / manual fixed-width parse — faster still, but changes parsing semantics; defer unless the trace still shows parse time.
- **Trip Details model on demand.** Rows keep only what they render; `trip(for:)` runs in the tap / navigation action. Where a row needs to know whether a trip *can* be built (e.g. to show a chevron or enable a swipe action), use a cheap check (board index and stop count) instead of building it. _Alternative:_ memoise `trip(for:)` per departure ID — still pays on first render of every row; rejected.
- **Sort in the model, not the view.** Compute the distance-sorted options in the Buses `Store` (or provider) when `nearby.buses` or the rider's location changes, decorating each option with its distance once before sorting. The view reads the stored array.
- **Narrow what drives the body.** Move reads of broad shared objects (navigation, tracker, ads) into the small subviews that actually display them, so their publishes don't invalidate the whole Buses body; and skip location-driven recomputation while the tab isn't selected, catching up on reappearance. _Alternative:_ hide the tab's content when unselected — rejected: it brings back the remount/placeholder cost the deferred-tab design avoids.

- **Same fix beyond Buses (added after the first re-profile).** `ShellTripListStopData.timeString` keeps one formatter per `AppSettings.TimeFormat`, and `ShellTripEndpointTimesRow` uses it; Union keeps one stop-time and one clock formatter. Behaviour (locale, time zone, pattern) is unchanged. The Union bus duration uses `AppTheme.durationLabel`, like train trips, and stays blank only when the timetable hasn't loaded.

## Risks / Trade-offs

- [Lazy trip building changes what a row knows before tap] → Keep the tap path's output identical (spec: Trip Details content unchanged); add a unit test comparing the old and new trip for a fixture departure.
- [Moving observations into subviews can miss an update] → Spec requires current data on return; verify by changing nearby data while on another tab.
- [Timing budget is device-dependent] → Measure on the same iPhone 15 Pro, Release, same script as the baseline.

## Migration Plan

No data migration. Rollback is a revert.
