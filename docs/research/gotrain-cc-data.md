# data.gotrain.cc assessment — November 12, 2026

Observed in the public browser UI and document scripts:

- https://data.gotrain.cc/?days=30 is a Union Station departure/platform history table. It includes trip numbers, scheduled times, weekday/weekend grouping, destinations and platforms by date. The page warns that historical platforms can differ from actual assignments.
- https://data.gotrain.cc/otp.html is a separate 30-day train performance table across seven GO rail corridors. It includes trip numbers, scheduled start/end, origin/destination and daily signed time values or CNCL/missing markers. The inspected cells did not document the precise delay measurement methodology.
- Both offer 7/14/30-day views and train filters. Their data is rendered into HTML; the inspected scripts filter existing rows, rather than fetching a documented JSON API.
- Links lead to public Grafana platform and OTP dashboards. No published reuse licence, API documentation or export link was found on the inspected pages. This is absence of evidence, not proof none exists.
- Direct server-side HTML requests returned 403. The browser could read the page; no access-control bypass was attempted. REA MCP tools/CLI were unavailable in this session; evidence above is ordinary browser observation, not REA runtime output.

## Useful additions once a supported export and reuse terms are confirmed

1. Union: historical most-used platform per train, clearly labelled historical and never replacing a confirmed live platform.
2. Train detail: observed delay distribution, cancellation counts and sample coverage over 30 days.
3. Corridor trends: separate from our station-level observations. Do not turn endpoint trip values into measured delays at every intermediate station.

Keep third-party imported records separate from our public GO observation history and rider reports. Preserve source, measurement method, timetable/service day, collection time, missing/cancelled markers and import version. Never count an absent record as on time or cancelled. Deduplicate by source + service day + trip variant/direction, not just trip number.

No automated import was added: a documented/supported data feed, reuse terms and delay methodology still need confirmation from the publisher. The current Metrolinx observation and permanent rollup collection continues independently.

## Follow-up after approval to integrate

On November 12, the user explicitly requested using the source. Standard Node HTTP requests successfully returned HTTP 200 without cookies or access workarounds, despite the earlier Python/browser-tool 403 responses. The public Grafana dashboard metadata also documented the delay thresholds and average-delay treatment. The attributed, cached historical import is now implemented; see [external train history](../external-train-history.md). This supersedes the earlier note that no import had been added.
