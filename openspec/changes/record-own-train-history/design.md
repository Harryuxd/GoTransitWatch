# Design

## Context

Checked on 2026-11-23:
- The collector has run since 2026-11-10, about once a minute, in the cron's background work. It keeps per-station samples for nine days and then one permanent daily rollup.
- Rollups exist for 2026-11-09 to 22. Full days hold 352-358 trains on weekdays and 175-205 on the weekend. 2026-11-14 and 15 are empty although 39 stations had trains scheduled; the cause is unknown because logs are gone. 2026-11-09 is partial.
- Rollups hold only the highest delay. Detailed samples hold each stop's delay, but early running is already clamped to zero. No platforms, cancellations, origin or destination are stored.
- The app hard-codes the data.gotrain.cc credit, needs `M-F`/`WKEND` groups, and needs 5 observations and a 60% share before it guesses a Union platform.
- The server has 11 of 12 functions.

## Goals / Non-Goals

**Goals:** usable punctuality on release, platform guesses after about a week, no new dependency.

**Non-Goals:** matching the publisher's figures exactly.

## Decisions

1. **Delay = the first reading at the last observed stop**, from detailed samples; later readings there are time after arrival. It is closest to arrival delay. The highest delay is kept separately. A train needs two observed stations to count.
2. **New per-day history key**, not a changed rollup, so existing rollups and station screens stay untouched. Written once with the existing hourly rollup, before the nine-day expiry.
3. **Backfill only from detailed days.** 2026-11-10 to 13 have only the highest delay; mixing two definitions would bias the result, so they are left out.
4. **Platforms**: one Union board read every two minutes behind a Redis cadence key, writing a day hash only when a value changes. Kept nine days until summarised. Polling every minute was rejected for cost; riding on rider sessions was rejected because it only covers tracked trains.
5. **Origin and destination** are recorded going forward from the feed. Backfilled trains leave them empty, and platform rows are Union departures by definition.
6. **Schedule group** comes from the service day: weekday `M-F`, weekend `WKEND`, Ontario holiday `WKEND` only if the timetable for that day matches the weekend one; otherwise `special`, which the app already ignores.
7. **Source choice per response**: current publisher, else own with 5+ days, else stale publisher, else unavailable. Sources are never merged.
8. **Opt-in parameter `own=1`**. Without it, released apps and the live website would credit our data to someone else.
9. **Unknown counts are omitted**, with `source` and `days` added. New clients decode them as optional; the aggregate is rebuilt at most every six hours and cached in Redis.

## Risks / Trade-offs

- [Detailed days expire daily from 2026-11-26] → ship the backfill first; each day's delay loses one day of history, not the feature.
- [The feed misses a final stop] → two-station minimum, labelled as observed delays.
- [Empty days go unnoticed] → warning log and a usable flag.
- [Extra Metrolinx load] → two-minute cadence, isolated from pushes, and an environment switch to stop it.
- [Hobby compute] → one small read every two minutes and one hourly summary; check usage a day after deploy.

## Migration Plan

Deploy the recorder and backfill first, then the endpoint, then the website and app. Roll back by redeploying; stored keys are additive.
