# Proposal

## Why

Train history comes from a publisher whose site now answers our server with HTTP 403, so riders see none. The server already stores per-train delays from the Metrolinx feed every day; using them removes the dependency. Detailed records are deleted after nine days: the 2026-11-16 day expires early on 2026-11-26.

## What Changes

- Summarise each completed service day into one permanent per-train history record: last-observed delay, highest delay, stations seen and, at Union, the last posted platform.
- Backfill from the detailed days still stored when this ships (2026-11-16 onward if shipped by 2026-11-25).
- Start recording Union platforms from the public departures board, at most once every two minutes.
- Let `stations/history` answer from our own records when the publisher's import is not current and we hold at least five usable days.
- Serve our own records only to clients that ask for them, because released apps and the current website credit all history to data.gotrain.cc.
- Update the app and website to ask for them, credit Metrolinx, and show how many days they cover. New strings in all supported languages.
- Log when a day with scheduled trains yields no observations (2026-11-14 and 15 were empty).

**Out of scope:** getting around the publisher's block, buses and UP Express, cancellation history, per-stop predictions, changing Free or Pro gating.

## Capabilities

### New Capabilities
- `own-train-history`: recording train punctuality and Union platforms from the Metrolinx feed and offering them as history. Free and Pro access follow the screens that show history today.

### Modified Capabilities

None. No main spec exists yet. This builds on the pending `fix-station-history-and-trim-endpoints` change and does not contradict it.

## Impact

- `live-activity-server`: `lib/station-observations.ts`, `lib/station-dashboard.ts`, a new history builder, `lib/station-history-handler.ts`, tests, docs. No new function (11 of 12 stay in use).
- Metrolinx: up to 720 extra Union board requests a day.
- Redis: about 25-45 KB per day, roughly 15 MB per year on top of 29 MB now.
- iOS `StationPerformanceService` and history credits; `site/web/stations/external-history.js`; `Localizable.xcstrings`.
