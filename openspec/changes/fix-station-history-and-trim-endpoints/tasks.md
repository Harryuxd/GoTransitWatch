# Tasks

## 1. History survives failed imports (server)

- [x] 1.1 Raise the snapshot lifetime to 30 days and enforce it from `importedAt` when reading; verify tests at 10 and 31 days
- [x] 1.2 Store the last attempt's status and choose the back-off by cause (24 h for 403/429, 1 h otherwise); verify tests for 403, 429, 503 and timeout
- [x] 1.3 Return the coarse status and attempt time from `stations/history` in the ok, stale, refused and error states; verify tests cover each and that no raw error text appears
- [x] 1.4 Update `docs/external-train-history.md` with the 403 finding, expiry, back-off and permission rule; verify it matches the code

## 2. App keeps its last good copy

- [x] 2.1 Stop an unavailable response replacing a good disk copy under 30 days old in `StationPerformanceService`; verify a unit test, including that older copies are dropped
- [ ] 2.2 Verify loading, empty, stale and error states on station sheet, trip details, arrival forecast and Union platform guesses are unchanged (no new rider-facing text, so no localization task)
- [x] 2.3 Confirm Free and Pro access to those screens is unchanged by running their existing tests

## 3. Remove the unused endpoint

- [x] 3.1 Check Vercel request logs for `/api/assistant` traffic and stop to ask the owner if there is any; verify by recording the result in the change
- [x] 3.2 Delete `api/assistant` and `lib/assistant-budget.ts`; verify typecheck passes and no reference remains
- [x] 3.3 Add the 12-function limit test; verify it passes at 11 and fails with a temporary set of 13
- [x] 3.4 Update the server README and `memory.md` (change log and Last updated); verify both list the 11 endpoints

## 4. Integration

- [x] 4.1 Run the server suite and typecheck; verify no failures beyond the known "shadow ticks record attention alerts" test
- [x] 4.2 After the owner approves a deploy, verify `/api/assistant` is 404, the other URLs answer as before, and the history status is correct

## Workflow follow-up

- Owner: contact data.gotrain.cc about automated access. History cannot refill until an import is allowed.
- Owner: remove assistant-only Vercel variables such as `GEMINI_API_KEY`.
