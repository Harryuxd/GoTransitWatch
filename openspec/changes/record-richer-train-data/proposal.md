# Proposal

## Why

Our train history drops detail it already receives: early running is saved as zero, train length is discarded, per-stop delays are deleted after nine days, and only the last Union platform is kept. It also has no cancellations. None of this can be recovered later.

## What Changes

- Keep the signed delay beside the existing clamped one, so early running becomes known.
- Record each train's car count.
- Keep one delay per stop per train permanently, in a separate compact record.
- Record when each Union platform was posted and changed, with the train's scheduled time.
- Record cancellations from the train exceptions feed under a strict rule, because most rows flagged cancelled are replaced variants of trains that ran.
- Report early figures in `stations/history?own=1` once every counted run has a signed delay; until then they stay absent.
- Keep cancellations recorded but hidden until a review of at least ten service days.

**Out of scope:** showing cancellations, car counts, per-stop delays or posting times to riders; skipped stops; elevator history; UP Express; buses; crowding (the feed's occupancy read EMPTY for every vehicle in rush hour); GO's fleet feed, which refuses our key. No app or website change. Free and Pro access is unchanged.

## Capabilities

### New Capabilities
- `train-data-recording`: what train detail is recorded from public feeds, how it is validated and when it may be shown.

### Modified Capabilities

None. Builds on the pending `record-own-train-history` change.

## Impact

- `live-activity-server`: station observations, train history, Union platforms, own history, a new cancellations recorder, the cron, tests and docs. No new function (11 of 12 in use).
- Metrolinx: 288 extra requests a day (6 KB each) for exceptions; nothing extra for the rest.
- Redis: about 20-25 KB more per day (measured: compact per-stop data for 358 trains is 17 KB), roughly 9 MB a year.
