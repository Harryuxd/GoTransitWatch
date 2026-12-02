# Buses tab render cost — 2026-12

OpenSpec change: `buses-tab-render-cost`. Riders saw choppy Routes ↔ Buses switches (300 ms+ every time) and a lag opening (~1100 ms in TestFlight) and dismissing (~400 ms) Trip Details. All of it is the off-screen Buses tab re-running its body on the main thread.

## How it was measured

- **Build:** local Release (`-configuration Release`, dev-signed so `get-task-allow` is on; TestFlight builds can't be profiled), iPhone 15 Pro, iOS 26.
- **Recording:**

  ```sh
  xcrun xctrace record --device <udid> --template "Time Profiler" \
    --instrument "Points of Interest" --instrument "Hangs" --instrument "Hitches" \
    --time-limit 180s --output /tmp/go-profile.trace \
    --launch -- com.harryuxd.gotransittracker
  xcrun xctrace symbolicate --input /tmp/go-profile.trace --dsym <GO transit watch.app.dSYM>
  ```

- **Rider script (during the 180 s):**
  1. Wait about 5 seconds on the first screen.
  2. Switch Routes → Buses → Routes → Buses → Routes, about 2 seconds apart.
  3. In Search, search a bus or transfer route (Brantford → Union) and wait for results.
  4. Open a trip, wait 3 seconds, dismiss it. Three times.
  5. Open the Union tab and wait about 5 seconds.
- **Analysis:** export `time-profile` with `xctrace export --xpath '/trace-toc/run[@number="1"]/data/table[@schema="time-profile"]'`, keep main-thread samples inside each Hangs window, and count inclusive app frames (stacks are in `tagged-backtrace`). ~1 sample per ms.

## Baseline (before)

### Hangs

| Window | Hangs (ms) |
|---|---|
| Tab switch, heavier direction | 575, 570, 566 |
| Tab switch, lighter direction | 439, 405, 417, 419, 364 |
| Trip Details open | 555, 557, 554 |
| Trip Details dismiss | 402, 425, 465 |

Signposts: `open.tripDetail` ~300 ms on the first opens (107 ms on a later one); Search `firstRow` 164 ms, `complete` 1.52 s, `buildMain` 8.6 ms. Launch had two ~276 / ~300 ms first-frame hangs (date picker, row layout) — out of scope here.

### Where the main thread went

Main-thread samples summed over each group's windows (inclusive):

| Group | Samples | `NearbyBus.trip(for:)` | of which `NearbyBusPlanner.date(of:)` | `ShellBusesView.sortedByDistance` (via `pinnedChrome`) |
|---|---|---|---|---|
| Tab switch ~570 ms | 1684 | 789 (47%) | 781 | 307 (18%) |
| Tab switch ~410 ms | 1998 | 892 (45%) | 876 | 332 (17%) |
| Trip Details open | 1642 | 624 (38%) | 615 | 238 (15%) |
| Trip Details dismiss | 1286 | 489 (38%) | 479 | 178 (14%) |

Top frames in every window, top-down: `ShellBusesView.body` → row closures → `NearbyBus.trip(for:)` → `Collection.map` over stops → `NearbyBusPlanner.date(of:)` → `NearbyBusPlanner.timeFormatter()` (new `DateFormatter` per call; leaves in `libicucore`: `UnicodeString` copy/destroy, `ustr_hashUCharsN`). Separately, `pinnedChrome` → `sortedByDistance` with the distance computed inside the sort comparator.

None of these windows involve the network (API calls measure 0.15–0.35 s and run off-main).

## After (2026-12-02, same build settings and device)

Two 180 s recordings (`/tmp/go-profile-after.trace`, `/tmp/go-profile-after2.trace`) after the shared formatter, row trips without stops, the Store-side distance sort and the `ShellBusesTab` host.

- **Routes ↔ Buses switches:** no hang recorded (before: 364–575 ms each). Rider: "no delay".
- **Buses work on the main thread, whole 180 s:** `ShellBusesView.body` ~40 ms, `NearbyBusPlanner.date(of:)` ~70 ms, `sortedByDistance` and the full `trip(for:)` absent (before: ~300 ms and ~800 ms *per hang*).
- **Trip Details open:** hangs 448 / 455 / 452 ms (before 555 / 557 / 554); `open.tripDetail` 342 / 350 / 348 ms. Buses contributes 5–8 ms per hang (before ~240–310).
- **Trip Details dismiss:** 340 / 325 / 440 ms (before 402 / 425 / 465).
- Search: `search.firstRow` 88–212 ms, `search.buildMain` 0.1–187 ms.

### After the Search-row and Union formatter fixes (`/tmp/go-profile-after3.trace`)

- **Hangs (Instruments, ≥250 ms):** one, 252 ms at launch. None on tab switches, Trip Details open/dismiss, Search or the Union board (before: 14 between 364 and 575 ms).
- **Trip Details open:** `open.tripDetail` 137 / 135 ms (before ~300). Longest main-thread stretch 205–211 ms, of which 32–40 ms is app code; the rest is SwiftUI/UIKit sheet presentation.
- **Union bus board load:** longest stretches 169 / 186 ms (before ~400 ms hangs), ~150 ms of it still `UnionBusDeparture.stopDate` parsing every stop of every timetable trip on the main thread, now with a shared formatter.
- **Other stretches over 100 ms:** first `UIDatePicker` creation (~230 ms ×2), `ScheduledTripBuilder.journeyCandidates` (251 ms, Search build), `JSONValue.normalizedKey` decode (198 ms).
- Rider check on device: nearby-bus Trip Details and Union bus durations look right.

### What was left after the first two runs

| Hang | Main-thread time | Cause |
|---|---|---|
| Trip Details open / dismiss | ~45% | `ShellTripScheduleRow.body` → `ShellTripListStopData.placeholderStopItems` → `timeString(_:format:)` builds a `DateFormatter` per stop label, for every visible Search row, on each pass |
| Union bus board load (~400 ms ×2) | ~93% | `UnionBusDeparture.boardStops` → `stopDate(_:)` builds a `DateFormatter` per stop of every timetable trip |
| First Search / Settings open (~250–360 ms) | — | first-mount cost (date picker, field rows, Settings content) |
