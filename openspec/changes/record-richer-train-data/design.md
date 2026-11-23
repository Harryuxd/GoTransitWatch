# Design

## Context

Measured on 2026-11-23 about 18:06 and later, read-only:
- The train feed carried `Cars` for all 41 trains (32 of 12, 8 of 10, 1 of 6); 16 read a negative delay. `extractStopObservations` clamps delays at zero, and station rollups rely on that.
- The train exceptions feed had 17 rows, 9 flagged cancelled. Eight carry letters (`E6504W`, `E2706Q`) or belong to number 1, which has no timetable; trains 6504, 2706 and 2712 were observed the same day. Only plain `9709` was flagged, timetabled and unobserved. Flags on single stops appear only on lettered rows, so skipped stops are excluded here.
- The daily record is read 30 at a time for the aggregate; a weekday is 43 KB.

## Goals / Non-Goals

**Goals:** stop losing data now; never publish a wrong cancellation.

**Non-Goals:** rider-facing features.

## Decisions

1. **Add `signed` beside `delaySeconds` in samples.** Unclamping the existing field would change every station figure.
2. **Per-stop data in its own key** (`train-stops:v1:day:<day>`), one compact string per train, so the 30-day aggregate does not triple in size. Saved with the daily record under the same once-only rule.
3. **Cars: most reported value**, kept as counts during the day in the sample record.
4. **Posting log** in a separate hash beside today's platforms, so the existing hash and its readers are unchanged. Written only on change, so it adds one write per change.
5. **Cancellations**: read `/ServiceUpdate/Exceptions/Train` every five minutes, keep per-day counts of plain-number cancelled readings, and decide when the day completes using the timetable and observations. Deciding live was rejected: a train flagged early may still run.
6. **Timetable check** uses the cached trip schedule for flagged numbers only, normally a handful a day, with a failure meaning unknown, not cancelled.
7. **Unusable days** decide nothing.
8. **Early threshold** is under -60 seconds, as the publisher used, so figures stay comparable.

## Risks / Trade-offs

- [A cancelled train replaced by another number] → counted once as cancelled; noted in docs.
- [GO flags a train after it ran part-way] → observed, so not counted; hidden until review.
- [Extra Redis commands on the hot sample path] → fields are added to existing writes only.
- [Hobby compute] → one small request every five minutes, with an off switch.

## Migration Plan

Additive keys and optional fields. Deploy once; days already saved stay as they are. Roll back by redeploying.
