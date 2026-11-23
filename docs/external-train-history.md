# External train history

The website now imports the public historical tables at https://data.gotrain.cc/ and https://data.gotrain.cc/otp.html. The publisher is credited beside the history section, with a source link and per-train links back to the original table. It supplies factual train records; source descriptions, branding and dashboard UI are not copied. No documented export API or reuse licence was found during the bounded inspection. Integration uses the currently public HTML tables, which can change.

## What riders see

- Station directory: recent line performance across all seven GO rail corridors; its existing live and seven-day station observations stay separate.
- Station detail: searchable whole-trip history for trains on the station's lines, prioritising train numbers from upcoming departures; line summaries can be expanded.
- Union detail only: most-used historical platform with its observation count. This never fills a live platform field or changes a rider's app/Live Activity.

Historical tables may include trains that pass through or terminate short of an individual station; this is labelled *whole-trip history on the station's lines*, not station arrival performance. Train variants and schedule groups remain separate.

## Collection and reliability

`lib/external-history.ts` parses the tables with parse5. `api/cron/poll.ts` launches collection separately from rider push work. A shared Redis lock and six-hour cadence limit requests to two source pages per refresh, regardless of visitor count. Requests identify GOTransitWatch and use fixed source URLs, request timeouts and a 4 MB size limit per page. There are no browser cookies, access-control workarounds or user-supplied fetch URLs.

The last successful validated aggregate is cached under `external-history:gotrain-cc:v1` for 30 days. The public read-only `GET /api/stations/history` returns line summaries; `?code=UN` or another valid station adds train summaries on its lines. Requests do not fetch the publisher. Imports are labelled stale after 12 hours, or when the last attempt failed; missing data remains unavailable. Failures preserve the prior snapshot. They retry no more than hourly, or after 24 hours when the publisher answers 403 or 429. The response carries a coarse `status` (`ok`, `stale`, `refused`, `error`) and `lastAttemptAt`; raw errors stay in the logs.

Source timestamp, actual table month/day headers and current Toronto date establish the window. Only completed source days within the past 30 calendar days are used, so a source table containing today and 29 prior days currently contributes 29 completed days. No backdated data is invented. Store source timestamps separately for performance and platform tables.

Schema, dates, values, duplicates and seven-line coverage are validated before replacing the cached snapshot. If the publisher changes these, collection fails closed rather than silently showing zeros. The public HTML endpoint is not a guaranteed API; monitor collection failures before extending this into critical trip decisions.

## Publisher refusal (found November 23, 2026)

Production requests to data.gotrain.cc are answered with HTTP 403, so history has been unavailable since the last good copy expired. The parser still works on the pages. Treat the 403 as a refusal: do not change the identity, region or network to get around it. Resuming imports depends on the publisher allowing our server.

## Our own records (recording only; not yet shown to riders)

`lib/train-history.ts` builds one permanent record per completed service day from the station collector's detailed samples, saved by the cron at most hourly under `train-history:v1:day:<day>`. A saved day is never rewritten. The first run backfills every day whose samples are still stored (they expire after nine days).

- Delay is the first reading at the last station where the train was seen stopped. Later readings there are time spent after arrival. The highest delay is kept separately.
- A train needs two observed stations and a known GO rail line. Early running reads 0, and cancellations are not recorded, so neither can be reported.
- Origin and destination come from the feed's first and last stop; days backfilled from older samples do not have them.
- A day with trains scheduled but none usable is saved with `usable: false` and logs a warning. A day with no samples and no timetable is not saved.
- Union platforms come from the public departures board (`lib/union-platforms.ts`), read at most every two minutes and only when the board's own timestamp is under three minutes old. The last posted platform per train is kept for nine days under `union-platforms:v1:day:<day>`, then joins that day's record. A dash never erases a posted platform, and a trip number used twice in a day gets none. It is never shown as today's platform. Set `UNION_PLATFORM_HISTORY=0` to stop.
- From late November 2026 each train also carries `lastSignedDelaySeconds` (the same reading with early running negative) and `cars` (the car count reported most often that day). Station figures still use the clamped delay. A train waiting at its origin can read minutes early; that is never its arrival delay.
- `train-stops:v1:day:<day>` keeps the first delay seen at every stop, in running order, as `UN:0 BL:82` per `LINE|TRIP|START`. `signed` is false when any delay that day was saved clamped, so early running may read 0. It is written once, with no expiry, and the first run also backfills days whose samples are still stored.
- The same record holds `platformPosts`: when each Union platform was first seen and each change, with the scheduled departure. Times are accurate to the two-minute reading; an empty time means it was posted before logging began. A platform removed from the board is not a change. The working log is `union-platforms:v1:log:<day>`, kept nine days.
- Everything is in Upstash Redis and holds no rider data.
- November 10-13, 2026 are not included: only their highest delays survive.

## Metrics

- Timed trips: numeric `minutes:seconds` values, including negative/early values.
- Within 5 min: values at or below 300 seconds divided by timed trips. Explicit cancellations are listed separately; this isn't an official GO on-time rate.
- Average delay: `mean(max(reportedSeconds, 0))`, excluding cancellations and missing records. This matches the source's published average-delay dashboard's treatment of early running.
- Cancellations: explicit `CNCL` only. Dashes and blanks are unknown, never cancelled or on time.
- Platform pattern: numeric recorded platforms on matching Union-origin rows only. Line, exact train variant, schedule group, timetable start time and destination must match. Cancelled/missing platform cells don't contribute. Historical platform labels never mean confirmed or scheduled today.

The source public Grafana dashboard at https://grafana.jeremy.click/public-dashboards/313d04bc852e4a3882457597261dcb48 exposed the definitions `delay_seconds <= 300` and clamping negative delay to zero. Its JSON was read anonymously at the public dashboard endpoint; no database connection or private credentials were used.

## Validation

`npm run typecheck` and `npm run test:notifications` in `live-activity-server`; the latter includes the history parser/metric tests. Tests cover signed seconds, missing/cancelled samples, current-day exclusion, variant and inbound-platform separation, changed schemas, malformed dates/values, duplicate rows, source staleness and December/January rollover. Browser QA covers source attribution, train search, line filtering, historical chips and responsive overflow.

Initial import on November 12, 2026: 579 train variants across seven lines, October 14–November 11. For weekday trip 3539: 21 timed records, 2.8 min average reported delay, 20 at or below five minutes; Union platform 5/6 on 19 of 19 recorded platform observations.

Published November 12, 2026: backend `dpl_hmxkRnCmQtYGuuw4YADZ29FYvmUU`, Cloudflare Pages `83bf13a0`. Verified live API responses for network, Union, Brampton and unknown station; browser-tested search, no results, pagination, line filters, source links and 390 px mobile overflow. All 124 backend tests and 10 notice UI logic tests pass, alongside TypeScript and syntax checks. Production screenshot: `docs/design-references/external-train-history.png`.
