# Tasks

## 1. Record and backfill (server, time-sensitive)

- [x] 1.1 Build a completed-day history record from detailed samples (last and highest delay, two-station minimum, usable flag); verify unit tests including an empty day and a single-station train
- [x] 1.2 Save it once per completed day in the hourly rollup and backfill the detailed days still stored; verify tests that it is idempotent and never rewrites a saved day
- [x] 1.3 Log a warning for a scheduled day with no observations; verify a test
- [x] 1.4 Record origin and destination going forward; verify a test with and without them in the feed
- [x] 1.5 Document the record, its definition and the backfill limits in `docs/external-train-history.md`; verify it matches the code

## 2. Union platforms (server)

- [x] 2.1 Read the board at most every two minutes in background work, with an off switch; verify tests for cadence, off switch, and that a failure does not affect the poll
- [x] 2.2 Keep the last posted platform per train and fold it into the day record; verify tests for 9 then 9 & 10, no platform, and dash

## 3. History response (server)

- [x] 3.1 Aggregate the last 30 days by line and train with schedule groups, omitting unknown counts, cached six hours; verify tests with known figures, a holiday and unusable days
- [x] 3.2 Choose the source per the spec behind `own=1`; verify tests for publisher current, refused with 8 days, 4 days, stale publisher, and no parameter
- [x] 3.3 Update the server README; verify the documented request works locally

## 4. Website

- [ ] 4.1 Request own history, credit the source used, show the day count and hide early and cancelled when absent; verify loading, empty, stale and error states in the browser at phone width

## 5. App

- [x] 5.1 Request and decode own history with optional early and cancelled counts; verify unit tests for both sources and an old cached copy
- [ ] 5.2 Show the right credit and day count on the station sheet, trip details and forecast, with loading, empty, stale and error states; verify in the simulator
- [x] 5.3 Confirm Union platform guesses still need 5 observations and 60%; verify existing tests with own-history data
- [x] 5.4 Add localized strings for every supported language per `TRANSLATION.md`; verify `scripts/check-localization.mjs`
- [x] 5.5 Confirm Free and Pro access is unchanged; verify the paywall tests

## 6. Integration

- [ ] 6.1 Run server and app suites; verify nothing fails beyond the failures already known
- [ ] 6.2 Update `memory.md` (change log and Last updated); verify it names the source order
- [ ] 6.3 After the owner approves a deploy, verify the backfilled days, two polls, the plain and `own=1` responses, and usage the next day

## Workflow follow-up

- Owner: approve the deploy by 2026-11-25 to keep 2026-11-16.
- Owner: still worth asking gotrain.cc about access.
