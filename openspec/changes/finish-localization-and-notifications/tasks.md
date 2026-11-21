# Tasks

## 1. Coverage gate and baseline

- [x] 1.1 Create `scripts/check-localization.mjs` (missing cells, specifier/plural parity, protected terms, state counts) and verify it reports today's baseline (185 / 30 / 2 missing) and exits non-zero.
- [x] 1.2 Add review-sheet export per language under `docs/localization/review/` and verify one sheet per locale lists every `needs_review` key with source text and translator comment.
- [x] 1.3 Hook the check into `scripts/run-ios-tests.sh`; verify the script fails on a deliberately removed cell and passes after restoring it.
- [x] 1.4 Document the gate and review workflow in `TRANSLATION.md`; verify the documented commands run as written.

## 2. Finish in-app catalogs

- [x] 2.1 Triage the 185 missing keys: mark format-only and glue keys `shouldTranslate: false`; verify the check reports only real words remaining.
- [x] 2.2 Translate the remaining real keys in `Localizable.xcstrings` for fr-CA, zh-Hans, zh-Hant, pa, es-MX, hi as `needs_review` with translator comments; verify the check shows 0 missing and 0 specifier mismatches, and `xcrun xcstringstool print` is clean.
- [x] 2.3 Translate the 30 widget keys and 2 InfoPlist keys; verify the check passes for both catalogs.
- [x] 2.4 Run the app in all 7 locales and the double-length pseudolanguage; capture screenshots of tab bar, Routes, platform chips, Settings and fix clipping with shorter variants; verify no truncated primary labels.

## 3. Status keys and Live Activity labels

- [x] 3.1 Add optional `statusKey` to `ContentState` in Swift and `live-activity-server/lib/types.ts`, populated where `statusLabel` is computed in `LiveActivityTripUpdater.swift` and `trip-updater.ts`; verify existing server tests pass and a new test covers each key.
- [x] 3.2 Make `attention-policy.ts` and `trip-updater.ts` prefer `statusKey` with regex fallback; verify `attention-policy.test.ts` passes for both payload shapes.
- [x] 3.3 Refactor `destinationStatusUnderTimeLabel`, `originStatusUnderTimeLabel`, `liveActivityDestinationStatusLabel`, `liveActivityStatusUnderTimeLabel`, `liveActivityFormatDelayDetail` and `TripReminderLiveActivity.swift` string matching to use the key and localized labels; add catalog entries in all locales and verify Live Activity previews in fr-CA and hi render localized status and delay detail.
- [x] 3.4 Add Swift unit tests for key-to-label mapping in `Go Transit-TrackerTests/`; verify they pass via `scripts/run-ios-tests.sh`.

## 4. Locale on the wire

- [x] 4.1 Add a supported-locale resolver (Swift) and send `locale` in `LiveActivityPushSessionClient`, scheduled-start and alert-subscription registrations; verify with a unit test for each supported and an unsupported language.
- [x] 4.2 Add `locale` to `RegisterSessionBody`, `ScheduledStartBody` and subscription types, stores and endpoints with `en` default and validation; verify new server tests cover present, missing and invalid values.
- [x] 4.3 Re-register on language change; verify via a test or manual run that switching the device language updates the stored locale.

## 5. Server message table

- [x] 5.1 Create `live-activity-server/lib/i18n/messages.json` and formatter (placeholders, plurals, fallback to `en` with missing-key log) for all 7 locales; verify unit tests for formatting, plural rules and fallback.
- [x] 5.2 Add parity tests: every key has 7 locales, placeholder sets match, protected terms (`PRESTO`, `GO Transit`) preserved, title ≤ 60 chars, payload < 4 KB; verify they pass.
- [x] 5.3 Replace hardcoded text in `attention-policy.ts` (11 message shapes) using the session locale; verify updated `attention-policy.test.ts` asserts French and Punjabi output and unchanged English output.
- [x] 5.4 Localize `scheduledStartAlert`, `favourite-alert-poller.ts` batch title/body and the "Service alert" default; keep Metrolinx alert bodies untouched; verify `scheduled-start.test.ts` and `favourite-alerts.test.ts` cover non-English locales.
- [x] 5.5 Add the `I18N_PUSH_ENABLED` kill switch (default on); verify disabling it yields English for all pushes.

## 6. Device notifications and verification

- [x] 6.1 Audit remaining device-composed notification strings in `TrackedTripNotificationManager.swift`, `ReminderManagers.swift`, `FavouriteAlertNotifier.swift`, `ReminderNotificationDelegate.swift`; add plural variants for counts and align wording with the server table; verify the coverage check passes with no new missing cells.
- [x] 6.2 End-to-end check in fr-CA and pa: schedule a reminder, register a tracked trip against the local server fixtures, and trigger delay, platform and arrival pushes; verify device and server notifications are in the device language with station and line names unchanged.
- [x] 6.3 Verify Free vs Pro behavior is unchanged (same notification set per tier) with the existing entitlement tests.

## 7. Memory

- [x] 7.1 Update `memory.md` (localization status, `statusKey`, locale on the wire, check script, review sheets) with a dated change-log entry and **Last updated**; verify the entry matches the final state.

## Workflow follow-up

- Deploy the server before the app release; announce review request to native speakers.
- Run `openspec validate finish-localization-and-notifications` and archive after review.
