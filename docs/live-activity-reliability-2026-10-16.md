# Live Activity reliability — October 16, 2026

## Evidence

- Device screenshots show a 5:45 PM departure still labelled “Boarding at Union” at 5:50 PM, alongside an independently delivered departure notification.
- The supplied October 13 hang report is from build 148. It records a completed 1,368 ms runloop hang. Symbolication against that archive's matching dSYM identifies `BusConnectionPlanner.load` / `plan` and `TransitDateParser.parseAPIDateTime`. The sampled stack repeatedly rebuilds date formatters / ICU parsing state.
- The hang report does not establish the cause of the later Live Activity freeze.

## Local changes

- Visible Live Activity countdowns now use system-rendered bounded `Text(timerInterval:)` timers. They do not require app polling or an executing widget timeline to advance; after the deadline they remain at zero.
- App updates expire live position after two minutes, or sooner at the next departure/arrival boundary. Cached position retains its original observation time. A timetable or NextService refresh alone cannot certify a train position.
- Server APNs updates now include `stale-date`, including immediate staleness when no matching live train is available. Previously server pushes could replace the app's freshness deadline without supplying one.
- Stale rail activities show last-known departure/arrival estimates and system timers, explicitly waiting for live confirmation. They do not continue showing a fresh Boarding/On Time claim. Bus journeys keep their existing schedule-only presentation.
- My Trips no longer displays train motion / station status labels. Service disruptions remain visible.
- Transit date formatters and successful parse results are reused under a lock. Bus planning warms the date cache in a cancellable background task before graph search, addressing the formatter work visible in the hang stack.

## Validation and release

- Targeted iOS suite passed: 35 tests, zero failures, covering clock/freshness policy, content-state building, bus connections, and post-midnight dates. The full-timetable bus tests now explicitly establish preview access and restore saved settings, avoiding dependence on host-app entitlement startup timing.
- Server checks passed: TypeScript, four new freshness tests, APNs fixture validation, and 24 existing notification/auth tests.
- These changes require a new app build and deployment of the updated Live Activity server. Local tests do not update installed builds or production.
- A fresh physical-device capture is still required to quantify remaining runloop stalls.

## Physical-device acceptance check

1. Install the updated build and start a tracked train before departure with network available.
2. Lock the phone and watch the timer without reopening the app. Check CarPlay and Dynamic Island where available.
3. Enable Airplane Mode before departure. The system timer should continue; by the departure boundary or freshness deadline, the rail card should show “Live update unavailable” and timetable estimates instead of frozen Boarding.
4. Keep the phone locked past departure. An elapsed schedule must not be treated as confirmation that the train actually left. Arrival's estimate should keep counting down; an expired timer stays at zero.
5. Restore connectivity with the app closed and verify a server update restores live information. Then open the app and confirm reconciliation.
6. Repeat with a genuine delay. Last-known estimates may be wrong offline; actual delays, platforms, positions and departures need a fresh feed.
7. Confirm My Trips has no station/motion status text, while cancellation/delay information remains available.

Local notifications can be scheduled in advance and delivered by iOS while offline. Their timely delivery does not prove a Live Activity was refreshed or that a departure actually occurred.

## Trip 3539 follow-up

The October 16 Schedule/Trip response for 3539 placed `MA`, `BE`, `BR` (00:05–00:19) before `UN` (23:34), then the other pre-midnight stations and `MO` (24:25). Treating this array as route order caused the Union–Brampton slice to collapse to reversed endpoints. The captured response is preserved in `Go Transit-TrackerTests/TestFixtures/trip_3539_unordered_midnight.json`.

The parser now normalizes overnight service days before slicing and uses scheduled order rather than computed-time order. Direct train rows resolve the actual timetable before retaining an embedded count. App and server Live Activity spines use the same ordered pattern. The actual 3539 pattern has seven stops after Union through Brampton.

The server also previously parsed a destination's `00:19` clock as earlier that same day, which could end an overnight Live Activity at its first poll. Destination clocks now roll to the next day when appropriate, with a regression test proving the session stays active before and during the ride.

Activity creation now precedes notification permissions, alert lookups and live-feed fetching. The first frame uses saved/cached data; live refresh follows. Start deduplication is per trip, so adding a second trip during the first start cannot be silently discarded. My Trips displays startup errors, including disabled system Live Activities or the concurrent-card limit.

Validation: 32 targeted iOS tests, final app/widget build, and 36 server tests passed. Physical-device acceptance still needs two distinct saves in quick succession, checking both Lock Screen cards before and after the 30-minute server-poll boundary. The server polling window remains 30 minutes before departure; it does not gate card creation.
