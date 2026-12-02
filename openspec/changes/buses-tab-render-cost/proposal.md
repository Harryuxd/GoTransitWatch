# Proposal

## Why

Riders see choppy tab switches (Routes ↔ Buses 300 ms+ on every switch, not just the first) and a lag when Trip Details opens (~1100 ms in TestFlight) and closes (~400 ms). An on-device Instruments trace (2026-12-02, Release build, iPhone 15 Pro) traced all three to one cause: the Buses tab's view body re-runs expensive work on the main thread, even while it is off-screen, costing 400–575 ms per pass:

| Hang | Main-thread time in `NearbyBus.trip(for:)` → `NearbyBusPlanner.date(of:)` | in `ShellBusesView.sortedByDistance` |
|---|---|---|
| Tab switch (~570 ms) | 47% | 18% |
| Tab switch (~410 ms) | 45% | 17% |
| Trip Details open (~555 ms) | 38% | 15% |
| Trip Details dismiss (~430 ms) | 38% | 14% |

The API is not involved (calls measure 0.15–0.35 s and run off-main), and Search itself is healthy (first row 164 ms; main-thread build 8.6 ms).

## What Changes

- Stop creating a new `DateFormatter` for every bus stop time; parse stop times with a shared formatter (or once, when the bus feed arrives).
- Build a nearby departure's Trip Details model only when the rider opens it, not for every row on every body pass.
- Compute the distance-sorted route options once when the nearby buses or the rider's location change, not inside the view body, and stop recomputing distances inside the sort comparator.
- Keep the off-screen Buses tab from re-rendering on app state it doesn't display (tab selection, Trip Details push/pop), so other tabs and Trip Details never pay for it.
- Apply the same shared-formatter fix where the first re-profile found it next: Search result rows' stop time labels (≈45% of the remaining Trip Details open/dismiss hang) and the Union bus board's stop times (≈93% of two ~400 ms hangs).
- Show a duration on Union bus trips, which was always blank.
- Re-profile with the same scripted trace and hold the result to a budget.
- No change to what the Buses tab shows, to Free vs Pro gating (Buses is available to all riders; Union departures, including buses, stay Pro under `unionDepartures`; no gate is added or removed), or to any network call.

## Capabilities

### New Capabilities
- `shell-tab-responsiveness`: How quickly the tab shell responds — tab switches and Trip Details open/dismiss stay within a main-thread budget, and tabs that are not on screen do no rendering work in response to unrelated app state.

### Modified Capabilities
- None. No specs exist yet under `openspec/specs/`.

## Impact

**Code**
- `Support/Transit/NearbyBusProvider.swift`: `timeFormatter()` / `NearbyBusPlanner.date(of:)`.
- `Views/Shell/Buses/NearbyBusRow.swift`: `NearbyBus.trip(for:)` call timing.
- `Views/Shell/Buses/ShellBusesView.swift`: `pinnedChrome`, `sortedByDistance`, the `trip(for:)` call sites (≈ lines 1166, 1331), and which observed objects drive its body.
- `Views/Shell/ShellTripScheduleRow.swift` / `ShellTripEndpointTimesRow.swift`: stop time labels.
- `Services/UnionBusDepartures.swift`: `stopDate` / `clock`; `Views/Shell/UnionV2View.swift`: Union bus trip duration.

**Related changes**
- Covers the remaining Trip Details open/dismiss lag tracked by `instant-trip-detail-progressive-search` (its `open.tripDetail` interval is ~300 ms; the extra hang is the Buses tab re-rendering behind it).

**Docs**
- Record the trace and before/after numbers in `docs/perf/`, and update `memory.md`.
