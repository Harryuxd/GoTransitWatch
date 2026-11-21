# Design

## Context

See proposal.md. Observed state (2026-11-20): `Localizable.xcstrings` 836 keys with 185 lacking all six locale cells (158 are real words such as "Arrived early", "Benches", "Bike racks"; the rest are format tokens or space-glue); widget catalog 173 keys / 30 missing; InfoPlist 5 keys / 2 missing; every existing cell is `needs_review`.

Device-composed notifications (`TrackedTripNotificationManager`, `TripNotificationCopy`, `ReminderManagers`, `FavouriteAlertNotifier`) already use `String(localized:)`. Server-composed pushes are hardcoded English in `live-activity-server/lib/attention-policy.ts` (11 message shapes), `scheduled-start-runner.ts` (`scheduledStartAlert`), `favourite-alert-poller.ts` and `favourite-alerts.ts` ("Service alert", "N service alerts").

Critical coupling: `ContentState.statusLabel` is an English wire value that both the server (`/arrived/i`, `/delay|late/i`, `/boarding/i`, `/departed/i`, `/cancel/i` in `attention-policy.ts`, `trip-updater.ts`) and the Live Activity widget (`localizedCaseInsensitiveContains("arrived")`, `DepartureStatus(fromString:)`) pattern-match. Localizing that string at the source would silently break alert logic and widget state. This is also why the Live Activity status helpers were left English in Phase 1.

## Goals / Non-Goals

**Goals:**
- Zero missing translatable cells; objective gate (script) instead of a memory note.
- Server pushes in the rider's language without changing which pushes fire.
- Remove English-string matching as the way status is understood.

**Non-Goals:**
- Native-speaker review itself (we produce the review sheets and the state workflow; people do the review).
- Machine-translating Metrolinx alert text.
- New languages, App Store metadata changes (done in Phase 1), website/legal-site localization.
- Changing Pro gating or which notifications exist.

## Decisions

1. **Keep `statusLabel` as an English wire value and add a stable `statusKey`.** Add an optional `statusKey` enum (`onTime|delayed|cancelled|boarding|departed|arrived|trackingUnavailable|...`) to `ContentState` (Swift + `types.ts`), computed where the label is computed. Widget and server prefer `statusKey` and fall back to the existing regex for old payloads. Rendering maps key to a localized label. Alternative: localize the label and update all regexes (rejected: breaks old builds and in-flight activities; regex per language is unmaintainable).
2. **Locale on the wire:** add `locale` (one of `en|fr-CA|zh-Hans|zh-Hant|pa|es-MX|hi`) to `RegisterSessionBody`, `ScheduledStartBody` and the alert-subscription body. Swift resolves via `Bundle.preferredLocalizations(from:)` against supported set; default `en`. Re-register/refresh when the language changes (`NSLocale.currentLocaleDidChangeNotification`). Alternative: `Accept-Language` header (rejected: the Live Activity token registration and cron paths don't carry it, and we need it stored per session).
3. **Server message table `live-activity-server/lib/i18n/`:** typed keys → per-locale ICU-style templates with named placeholders (`{line}`, `{station}`, `{minutes}`), a tiny formatter, and plural helper using `Intl.PluralRules`. Generated from a single source JSON (`i18n/messages.json`) so the same file can seed the Swift catalog entries and avoid wording drift; a test asserts each key has all 7 locales and identical placeholder sets. Alternative: send keys + args to the device and let the notification service extension render (rejected for now: needs mutable-content on every push and extension reliability; revisit if wording must live only in the app catalog).
4. **Protected terms by construction:** placeholders carry station/line values, and message templates are checked against the `TRANSLATION.md` do-not-translate list (`PRESTO`, `GO Transit`) by the test.
5. **Metrolinx alert bodies pass through unchanged;** only the wrapper title ("Service alert", "N service alerts") and the "check for delays" fallback are localized. The app notes in Settings (if present) that GO alert text is English.
6. **One coverage script `scripts/check-localization.mjs`:** reads the three `.xcstrings`, checks (a) missing cells vs `shouldTranslate`, (b) specifier/plural parity, (c) protected-term preservation heuristics, (d) state counts; non-zero exit on failure; also emits per-locale review sheets (CSV/MD) under `docs/localization/review/`. Wire into `scripts/run-ios-tests.sh`. Complements `xcstringstool` validation already in TRANSLATION.md.
7. **Fit verification:** per-locale launch with `-AppleLanguages`, plus the Xcode "Double-Length Pseudolanguage" run, with screenshots of the tab bar, Routes board, platform chips and Live Activity expanded/compact states. Strings that don't fit get shorter compact variants (`.compact` comment keys), not truncation.
8. **Rollout:** server ships first (locale optional, `en` default), then the app. Old app builds keep English pushes.

## Risks / Trade-offs

- Machine drafts shipped unreviewed → keep `needs_review` state, ship review sheets, prioritize fr-CA and zh/pa/hi review; communicate in release notes that translations are improving.
- Long push titles in pa/hi/es → length limit in tests (title ≤ 60 chars, payload < 4 KB) and compact alternates.
- Wording drift between app and server → single source `messages.json` for shared messages and a parity test; device-composed fallback remains in the app catalog.
- `statusKey` adds a wire field → optional, backward-compatible; regex fallback retained for one release.
- Locale change while a Live Activity is running → re-register on change; worst case the old language persists until the next update.

## Migration Plan

1. Deploy server with locale support (defaults to `en`); verify existing tests and a French fixture.
2. Ship app update that sends `locale` and `statusKey`.
3. After a release cycle, drop the regex fallback only if telemetry shows negligible old-build traffic.
Rollback: server ignores `locale` and uses `en` via a flag (`I18N_PUSH_ENABLED`).

## Open Questions

- Which review process and reviewers per language (family, community, paid service)? Doesn't block implementation.
