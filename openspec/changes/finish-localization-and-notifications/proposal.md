# Proposal

## Why

Phase 1 localization shipped drafts for six Ontario languages, but it is not finished: 185 of 836 app strings, 30 widget strings and 2 InfoPlist strings still have no translation, every translated cell is `needs_review` (machine drafts), and the Live Activity status helpers were left English. Notifications are only partly covered. Notifications composed on the device use `String(localized:)`, but those pushed by our Vercel server (can't-confirm, platform changed, delayed, boarding, approaching, arrival, trip-coming-up, favourite-alert batches) are hardcoded English, and the server doesn't know the rider's language. A rider on French or Punjabi sees a translated app and English lock-screen alerts, the moment where language matters most.

## What Changes

- Finish the in-app catalogs: translate the ~158 real untranslated keys (e.g. "Arrived early", "Benches", "Bike racks", "Delay or cancellation") in `Localizable.xcstrings`, the ~30 widget keys, and the 2 InfoPlist keys. Mark remaining intentionally-English keys `shouldTranslate: false` so the "missing" count is truly zero.
- Refactor the status-coupled Live Activity helpers (`destinationStatusUnderTimeLabel`, `originStatusUnderTimeLabel`, `liveActivityDestinationStatusLabel`, `liveActivityStatusUnderTimeLabel`, `liveActivityFormatDelayDetail`) to use status keys instead of English-string matching, then localize them.
- Add a repeatable coverage check (script) that fails on missing cells, format-specifier mismatches, or untranslated non-exempt keys across all catalogs, plus a pseudo-language / per-locale launch check for truncation in Dynamic Island, tab bar and capsules.
- Localize server-sent notifications: the app sends the rider's locale with session registration, scheduled-start registration and alert subscriptions; the server renders push title/body from a locale-keyed message table (same 7 locales, same do-not-translate glossary) and falls back to `en`.
- Localize device-composed notifications that remain fragile (batched favourite alerts, reminders) and keep Swift and server wording in sync through shared message keys.
- Keep Metrolinx-authored alert text as published (English or as GO provides); only our own wrappers and titles are translated.
- Human review workflow: export a review sheet per language so a native speaker can approve; move strings from `needs_review` to `translated` as reviewed.

## Capabilities

### New Capabilities
- `app-localization`: In-app string catalog completeness, quality gates and locale-aware formatting for the 7 supported languages (app, widgets, InfoPlist, Live Activity labels).
- `localized-notifications`: Locale selection and rendering of all local and server-pushed notifications (trip, platform, delay, boarding, arrival, scheduled-start, favourite alerts).

### Modified Capabilities
<!-- No existing specs. -->

## Impact

- Swift: `Resources/Localizable.xcstrings`, `InfoPlist.xcstrings`, `GoTransitTrackerWidgets/Localizable.xcstrings`, `GoTransitTrackerWidgets/TripReminderLiveActivity.swift`, `Support/LiveActivity/*`, `Support/Notifications/TrackedTripNotificationManager.swift`, `Support/Alerts/FavouriteAlertNotifier.swift`, `Shared/ReminderManagers.swift`, `LiveActivityPushSessionClient.swift` (send locale).
- Server (`live-activity-server/`): `lib/attention-policy.ts`, `lib/scheduled-start-runner.ts`, `lib/favourite-alert-poller.ts`, `lib/favourite-alerts.ts`, `lib/types.ts` (add `locale`), session/scheduled-start/alert-subscription stores and endpoints, new `lib/i18n/` table; tests in `live-activity-server/tests/`.
- Scripts and docs: new `scripts/check-localization.mjs`, `TRANSLATION.md` additions, `memory.md`.
- Free vs Pro: no gating change. Notification features keep their current Pro gating; localization applies equally to Free and Pro users.
- Risks: machine-translated copy shipping unreviewed; push text length in Live Activity alerts; older app builds sending no locale (fall back to `en`); server and app wording drifting.
