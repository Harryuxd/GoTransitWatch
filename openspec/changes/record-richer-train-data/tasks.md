# Tasks

## 1. Data already received (do first)

- [x] 1.1 Keep the signed delay in samples and the daily record without changing station figures; verify tests for early, origin waiting and unchanged rollups
- [x] 1.2 Record the most reported car count; verify tests for changes, missing and zero
- [x] 1.3 Save compact per-stop delays once per completed day; verify tests for order, idempotency and size on a real day by dry run
- [x] 1.4 Log Union platform posting and change times; verify tests for posted, widened, removed and repeated
- [x] 1.5 Document each field, its meaning and cadence in `docs/external-train-history.md`; verify it matches the code

## 2. Cancellations (recorded, hidden)

- [ ] 2.1 Read train exceptions at most every five minutes with an off switch; verify tests for cadence, off switch, failure isolation and lettered rows
- [ ] 2.2 Decide cancellations when a day completes; verify tests with the 2026-11-23 rows: 9709 cancelled, 6504, 2706 and 2712 not, number 1 not, unusable day nothing, schedule failure nothing
- [ ] 2.3 Verify a test that no history response carries a cancellation count

## 3. Early figures

- [ ] 3.1 Report early counts only when every counted run has a signed delay; verify tests for mixed and complete windows
- [ ] 3.2 Verify the existing app tests decode a response with early counts and no cancellations

## 4. Integration

- [ ] 4.1 Run the server suite and typecheck; verify nothing fails beyond the known "shadow ticks" test
- [ ] 4.2 Update the server README and `memory.md`; verify they name the new keys and off switch
- [ ] 4.3 After the owner approves a deploy, verify two polls, the next morning's saved day and Redis and compute use a day later

## Workflow follow-up

- Review recorded cancellations against GO notices after ten service days before any rider-facing plan.
