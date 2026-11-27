# Tasks

## 1. Shared fixture and short names

- [x] 1.1 Create `Go Transit-TrackerTests/TestFixtures/alert_scope_labels.json` from the 2026-11-27 live feed: one case per spec scenario (single station, several stations with a followed one, several without, line-wide, multi-line, text-only match, bus stop, title names station, title names line, no scope, batch same, batch mixed). Each case has the raw GO alert fields (`SubjectEnglish`, `Lines`, `Stops`), the favourites in order, the locale and the expected English title. Verify with a JSON lint and by checking that every spec scenario maps to a case id.
- [x] 1.2 Add `STATION_SHORT_NAMES` overrides to `live-activity-server/lib/station-names.ts`, plus a `shortStationName(code)` helper that falls back to the catalogue name with " GO"/" Station" removed. Go through every `STATION_NAMES` entry and override any that still read long (e.g. UN→Union, OS→Oshawa, HA→Hamilton). Verify with a test that asserts UN, OS, HA, SCTH, DA and a plain station.

## 2. Server label

- [x] 2.1 Extend `parseFavouriteAlerts` in `lib/favourite-alerts.ts` with `taggedLineCodes` (from `Lines`, GT→KI, train lines only, in GO's order) and `routeCodes` (bus routes from `Lines`), keeping `lineCodes` and matching as they are. Verify with new cases in `tests/favourite-alerts.test.ts`, and confirm the existing matching and fingerprint tests still pass unchanged.
- [x] 2.2 Add `alert_label.single`, `alert_label.more`, `alert_label.route` and `service_alerts.batch_title_labelled` to `lib/i18n/messages.json` in all 7 locales, keeping `{name}`/`{count}`/`{route}`/`{label}` verbatim and the names untranslated per `TRANSLATION.md`. Verify `tests/i18n.test.ts` passes, including its locale-coverage checks.
- [x] 2.3 Implement `scopeLabel(alert, favourites, locale)` in a new `lib/alert-scope-label.ts`: stations first (1 → name, 2+ → followed-first "+N"), then tagged line (followed first), then route. Return `null` when the title already names the place or there's no scope (the empty/error case: send the title unchanged, never an empty `[]`). Verify with a new `tests/alert-scope-label.test.ts` that runs every case in the shared fixture, and add it to the `test:notifications` script.
- [x] 2.4 Use the label in `deliverSubscriptionAlerts` (`lib/favourite-alert-poller.ts`): prefix single-alert titles, and use `service_alerts.batch_title_labelled` only when every eligible alert has the same label. Verify with poller tests using fake `send` that assert the exact title for single, batch-same and batch-mixed, and that `record` gets the same fingerprints as before.
- [x] 2.5 Check `classifyAlert` and the favourite-alert grading in `lib/qa-shadow.ts` against labelled titles, and strip a leading `[...] ` wherever titles are compared. Add a QA info log for alerts listing more than 9 stops (design risk). Verify `tests/qa-shadow.test.ts` passes with a labelled favourite alert added.
- [x] 2.6 Run the full server suite (`npm run test:notifications` in `live-activity-server`) and verify it is green. (283/284 pass; the one failure, "shadow ticks record attention alerts…" platform-change assertion, also fails on HEAD without this change.)

## 3. App fallback label

- [x] 3.1 Add the station short-name overrides on the app side (`AlertScopeStationNames` in `ServiceAlert+ScopeLabel.swift`, reading `GOStation.bundled`), with the same codes and values as 1.2. Verify with an XCTest that the app and server maps agree (the test reads the shared fixture's expected names).
- [x] 3.2 Add the label templates to `Go Transit-Tracker/Resources/Localizable.xcstrings` (`[%@]`, `[%1$@ +%2$lld]`, `Route %@`, labelled batch title) with translator comments, translated into fr-CA, zh-Hans, zh-Hant, pa, es-MX and hi, specifiers kept verbatim. Verify with `node scripts/check-localization.mjs` and `xcstringstool` validation (0 missing, specifier parity).
- [x] 3.3 Implement `ServiceAlert.scopeLabel(favouriteStations:favouriteLines:)` in `Support/Alerts/ServiceAlert+ScopeLabel.swift`, reading GO's ordered `stops` and tagged `lines` (not `indexedStopCodes()`) and returning `nil` in the no-label cases. Verify with an XCTest that runs every fixture case.
- [x] 3.4 Use the label in `FavouriteAlertNotifier.deliver` and `deliverBatch`, passing favourites in the rider's own order. Verify with an XCTest on the built `UNMutableNotificationContent` titles (single, batch-same, batch-mixed) and that dedup fingerprints are unchanged.
- [x] 3.5 Send favourite stations to the server in the rider's own order (deduplicated, not sorted) from `FavouriteAlertPushManager.synchronize`, so the server can pick the first followed station. Verify by reading the subscription body in a unit test or the diagnostics log.
- [ ] 3.6 Run the app test suite with `scripts/run-ios-tests.sh`, skipping known-hanging tests, and verify the new tests pass.

## 4. Docs

- [x] 4.1 Update `memory.md`: add a change-log entry (scope label rule, server + app, data findings from the 2026-11-27 feed) and update "Last updated". Verify the entry names `lib/alert-scope-label.ts` and `ServiceAlert+ScopeLabel.swift`.

## 5. Integration check

- [ ] 5.1 Deploy the server to production, follow Lakeshore East plus Danforth, Oshawa and Union on a test device, wait for the next new matching alert (or send a test push from a feed fixture through the sandbox environment), and verify the banner shows the expected label on the Lock Screen in English and one other language.
- [ ] 5.2 Install the new app build with remote delivery not yet subscribed (fresh install, before the subscription syncs) and verify the fallback banner title matches the server's for the same alert.

## Workflow follow-up

- Reply to the rider who sent the feedback once the server change is live.
- Archive the change after review.
