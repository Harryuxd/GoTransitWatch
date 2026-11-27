# Proposal

## Why

Our first piece of user feedback (2026-11-27): riders who follow several stations get banners like "Elevator closures" or "Tunnel closure" and can't tell which station they're about. GO's alert titles almost never name the station: in the 2026-11-27 live feed only 2 of 80 alerts did. The station code is in the alert data, but the notification drops it. The feedback asked for a `[Union]`, `[Danforth]` style prefix.

## What Changes

- Favourite service-alert notifications get a short **scope label** at the start of the title, so a rider can tell a station problem from a line problem before opening the alert:
  - Alert lists **no stops** → it covers the whole line → `[Lakeshore East]` (the line the alert is tagged with).
  - Alert lists **one stop** → `[Danforth]`, even if that station isn't a favourite.
  - Alert lists **several stops** → one station plus the count of the rest, with a followed station first → `[Danforth +4]`.
  - Bus alerts (stop codes are numbered bus stops, not stations) → the route label instead of a stop.
  - The title already names the station → no label (avoids `[Union] Union Station: …`).
- Batch notifications ("3 service alerts") get a label only when every alert in the batch shares it.
- Station names in the label use a short form ("Union", "Oshawa").
- The same rule applies to the server push and to the on-device fallback notifier, so both read the same.
- Which alerts reach a rider does not change. The text-based line matching (Stouffville or Kitchener alerts that mention Lakeshore East) is left as-is. The label shows the alert's own tagged line, so those alerts are no longer mislabelled.
- Alert detail screens and the alerts list are unchanged.
- Free vs Pro: favourite alerts are a **Free** feature, and the label follows them. No new gate.

## Capabilities

### New Capabilities
- `favourite-alert-notifications`: how service alerts that match a rider's favourite lines and stations are titled and presented as notifications, including the scope label.

### Modified Capabilities
<!-- None: openspec/specs has no existing capabilities. -->

## Impact

- **Push server** (`live-activity-server`): `lib/favourite-alerts.ts` (keep the alert's stop list and tagged lines for labelling), `lib/favourite-alert-poller.ts` (build the title), `lib/station-names.ts` (short names), `lib/i18n/messages.json` (label templates), tests in `tests/favourite-alerts.test.ts`. Needs a Vercel redeploy. No API or subscription-payload change.
- **iOS app**: `Support/Alerts/FavouriteAlertNotifier.swift` (same label on the fallback path), `Localizable.xcstrings` (label templates in all 7 languages).
- **Localization**: templates like `[%@]` and `[%@ +%lld]` are translated per `TRANSLATION.md`. Station and line names are never translated.
- **QA shadow**: `classifyAlert` in `lib/qa-shadow.ts` reads alert text. It may need to strip the label.
