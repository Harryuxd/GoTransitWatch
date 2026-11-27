# Design

## Context

See proposal.md (Why) and `specs/favourite-alert-notifications/spec.md` for the rules.

Favourite alerts reach a phone in two ways:

```
GO ServiceAlert + InformationAlert feeds
        |                                   |
        v                                   v
live-activity-server (cron, 1 min)          iOS app (scene active)
  parseFavouriteAlerts()                      AlertsFeed -> ServiceAlert
  matchingNewAlerts()                         FavouriteAlertNotifier.process()
  deliverSubscriptionAlerts() -> APNs         (only until remote delivery is on)
        |                                   |
        +-----------> notification <--------+
```

What the 2026-11-27 live feed (80 alerts) shows about GO's data:
- Train-line alerts (adjustments, delays, red banner) list **no stops**.
- Station alerts (elevator, tunnel, parking, platform) list **exactly one** stop.
- Partial-line closures and e-ticket notices list **2 to 9** stops.
- Bus alerts list no stops or numbered bus stops (`00726`), and are tagged with route numbers.
- Only 2 of 80 titles name a station ("Dixie GO", "Bloor GO").
- About 6 alerts reach Lakeshore East riders only because their text mentions it (tagged ST, GT, or bus routes 88-96).

Today `FavouriteAlert` keeps `stationCodes` (the order GO lists them) and `lineCodes`, but `lineCodes` mixes tagged lines with lines found in the text, and bus route codes are dropped. On the app, `indexedStopCodes()` returns a `Set`, which loses GO's order.

## Goals / Non-Goals

**Goals:**
- One labelling rule, implemented the same way on server and app, checked against shared test cases.
- Decide the label from GO's raw data plus the rider's favourites only, with no extra network calls.

**Non-Goals:**
- Tightening the text-based line matching (who receives an alert).
- Labelling trip-tracking notifications (they already name their stations) or the alerts list and detail screens.
- An iOS `subtitle` line. The label goes in the title.

## Decisions

### 1. Label from the alert's own data, favourites only choose order
The label shows what the alert covers (stops, then tagged lines), not which favourite matched. Favourites only decide which station leads a "+N" label and which line wins on a multi-line alert.
*Alternative:* label with the matched favourite. Rejected: it shows `[Lakeshore East]` for a Pickering elevator alert and `[Union +2]` for line-wide alerts, which tells the rider the wrong scope.

### 2. Keep tagged lines separate from text-matched lines
`parseFavouriteAlerts` gains `taggedLineCodes` (from GO's `Lines`, GT→KI, train lines only) and `routeCodes` (bus route codes from `Lines`). `lineCodes` (tagged plus text) stays as-is for matching. The label reads only the tagged lines and routes, so a Stouffville alert that mentions Lakeshore East shows `[Stouffville]`.
*Alternative:* drop text matching. Rejected for this change: it changes who receives alerts, which is a separate decision.

### 3. A pure label function per platform, plus a shared fixture
- Server: `scopeLabel(alert, favourites, locale)` in a new `lib/alert-scope-label.ts`, returning the label text or `null`. `deliverSubscriptionAlerts` prefixes the title with it, and applies the batch rule over `eligible`.
- App: `ServiceAlert.scopeLabel(favouriteStations:favouriteLines:)` in `Support/Alerts/ServiceAlert+ScopeLabel.swift`, used by `FavouriteAlertNotifier.deliver` / `deliverBatch`. The app reads GO's ordered `stops` array directly, not `indexedStopCodes()`.
- A shared JSON fixture (`Go Transit-TrackerTests/TestFixtures/alert_scope_labels.json` (next to `service_alerts_minimal.json`, which server tests already read)) holds real alerts from the 2026-11-27 feed with the favourites and expected labels. Server tests (`node --test`, in the `test:notifications` script) and app tests (XCTest, the `TestFixtures` folder is already bundled) both run against it, so the two stay in step.
*Alternative:* label only on the server and drop the app path. Rejected: the fallback still delivers before a subscription syncs, and riders would see two formats.

### 4. Short station names: an explicit override map
A small `STATION_SHORT_NAMES` override (server `lib/station-names.ts`, app alongside the station catalogue) maps only the codes whose catalogue name is long or has a suffix, for example UN→Union, OS→Oshawa, HA→Hamilton, SCTH→St. Catharines. Every other code uses its catalogue name with a trailing " GO" or " Station" removed.
*Alternative:* derive short names by regex. Rejected: names like "Durham College Oshawa" or "Hamilton GO Centre" don't follow a pattern.

### 5. What counts as a GO station
A stop code counts as a station if it is in the station catalogue (server `STATION_NAMES`, app `GOStations`). Codes that aren't (numbered bus stops) are ignored. If no listed stop is a station, the alert falls through to the line or route rule.

### 6. Title-already-names-it check
Before prefixing, compare the alert title, lowercased, against the label's name and the catalogue name, with "GO"/"Station" stripped. If the title contains either, send it unchanged. For "+N" labels, only the named station is checked.

### 7. Localization
- Server `messages.json` gets `alert_label.single` (`[{name}]`), `alert_label.more` (`[{name} +{count}]`) and `alert_label.route` (`Route {route}`), in all 7 locales. The batch title becomes `{label} {count} service alerts` through a new `service_alerts.batch_title_labelled` key.
- App `Localizable.xcstrings` gets the same three templates with translator comments and `%@` / `%lld` kept verbatim, per `TRANSLATION.md`. Names are inserted as arguments, never translated.
- The `I18N_PUSH_ENABLED` kill switch still falls back to English templates.

### 8. Deduplication untouched
Fingerprints hash GO's alert content, not the title sent, so adding a label does not make a delivered alert look new. No migration of `deliveredFingerprints`.

## Risks / Trade-offs

- [GO changes how it fills `Stops` (for example line-wide alerts start listing every stop)] → labels become `[Union +12]`. Mitigation: a QA shadow check that logs alerts with more than 9 listed stops, so we notice and can add a "most of the line → line name" cutoff.
- [Longer titles get cut off on the Lock Screen] → GO titles are short (median 35 characters, longest 82, in the sample), and labels are short names. Accepted.
- [Server and app drift apart] → the shared fixture fails tests on either side.
- [QA shadow `classifyAlert` reads titles] → it only classifies trip alerts (platform, delay, boarding…), and favourite alerts are graded by their fingerprints. Check during implementation and strip a leading `[...] ` if needed.
- [Older app builds] → the server label works on every build because it is plain title text. The app fallback label only arrives with the new build. Accepted.

## Migration Plan

1. Ship the server change first (Vercel deploy). Labels show up for every subscribed rider right away.
2. Ship the app change in the next TestFlight/App Store build for the fallback path.
3. Rollback: revert the server deploy. No stored data changes.

## Open Questions

- Exact list of codes in the short-name override map. This is a data task during implementation and doesn't change the approach.
