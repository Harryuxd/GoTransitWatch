# Shared station alert briefs

The station status badge and brief now use only the official GO Transit ServiceAlert and InformationAlert APIs. Historical observations and the performance API do not determine the badge. A fresh pair of feeds with no relevant notices yields “No disruptions reported”; relevant notices yield “Service notices”; missing/stale source data yields unavailable. These labels do not guarantee that trains are operating normally.

## Data and applicability

`GET /api/stations?view=brief&code=UN&locale=en` returns version, stationCode, locale, status, alertCount, sourceUpdatedAt, fingerprint, and an optional brief (`text`, `sourceIDs`, `source`, `generatedAt`). It shares the existing function, so no extra Vercel function is required. Unknown station / missing station / unsupported methods return 404 / 400 / 405. Supported locales match the app’s seven languages; unsupported locales fall back to English.

Both official feeds must succeed and have source timestamps within three minutes (up to one minute of source clock skew). An HTTP success alone cannot establish an all-clear. Explicit station tags take priority over line matching: another station’s elevator outage is excluded even if it shares a line. Untagged station notices require a full station-name match. Expired/resolved notices are excluded; future notices stay marked upcoming. Current service notices are prioritized over facility and future notices before bounding the model input to twelve notices. Original notices remain visible in the app.

## Groq and Redis

Set `GROQ_API_KEY` in the server’s secret environment, alongside the existing Upstash Redis credentials. No key is bundled in iOS, committed, logged, or sent in the model prompt. At the user’s explicit request, the supplied key is configured as a Vercel production Secret and in the ignored, mode-600 local backend environment. Live requests verified it; its value is never included in documentation or app builds. The history exporter now recognizes Groq token patterns before archiving transcripts.

- `STATION_BRIEF_MODEL`: defaults to `openai/gpt-oss-20b`, which supports strict structured outputs. The server requests JSON text plus supporting alert IDs, low reasoning effort, at most 1,000 completion tokens, and a 4.5-second request timeout.
- `STATION_BRIEF_DISABLED=1`: disables AI summaries while retaining official status/notices.
- `STATION_BRIEF_DAILY_LIMIT`: defaults to 1,000 generation attempts per UTC day across stations/locales. Above that limit, official titles remain available. No AI request is made for a fresh empty alert set, missing configuration, or an unavailable Redis store.
- Source feed snapshots cache for 30 seconds, independently from brief caching. Every response still checks source freshness and notice expiry before returning any old generated text.
- Shared generated briefs cache for up to 24 hours. Keys include station, normalized locale, model, prompt version, Toronto date, and a SHA-256 digest of canonical alert content, scope, lifecycle dates and current/upcoming phase. Source timestamp-only changes do not invalidate a brief. Alert edits, additions, removals, expiration, lifecycle changes and locale/model changes do.
- Redis `SET NX EX 15` provides a generation lease across server instances. Process-local promises also coalesce requests. A concurrent cold instance returns official titles while the first generation runs; its next request picks up the shared AI result. Locks expire safely rather than using an unconditional delete.
- Groq failures, invalid responses and budget exhaustion use official titles; failure fallbacks cache for 45 seconds to avoid repeated paid retries. Redis failures skip AI entirely.

Alert strings are treated as untrusted data, with HTML stripped and no tools/web access exposed to the model. Output is length-bounded and checked for known source IDs, unsupported numerical claims, markup, URLs and completion truncation. Structured JSON guarantees shape, not factual accuracy; AI text is labelled and the status badge is determined independently. Only public alerts, public station metadata and the requested language are sent to Groq. No rider identifiers or location history enter the shared cache or prompt.

## iOS and activation

The app fetches briefs with a 30-second memory cache keyed by station/language. It hides stale AI text, can derive the badge from its existing fresh official-alert cache when the new server is unavailable, and refreshes full notices when the shared fingerprint changes. The status no longer depends on history availability. AI briefs and original-title fallbacks have different source labels; all new UI labels are localized with translations awaiting review.

Live AI generation was activated on 2026-12-03 in production deployment `dpl_6djQAdruEAbWv4kBUrLE45bq4eyp`. A brief-only release was staged against the current production source, checked, and promoted; the separate station event-performance endpoint/collector was subsequently activated in the network-wide station rollout. The public endpoint returned a cited AI brief, and a direct read confirmed the same text in shared Upstash Redis. The signed app build was installed and launched on Harry’s iPhone 15 Pro. DEBUG UI tests use explicitly labelled fixtures; ordinary phone launches use real APIs and never receive fixture text.

## Verification

Backend typechecking and all 23 focused brief/route/notices/function-limit tests pass. Five new iOS unit tests, existing alert preparation tests, the station photo/AI card UI test, and a signed phone build pass. The wider backend suite has 323 passing tests and two failures in unchanged `qa-shadow.test.ts` (date-dependent “No QA trips sampled” and the existing platform-change assertion). Existing localization gaps remain outside the four new fully populated UI labels.

The live check exposed an undated description of a future closure; prompt version 2 now requires the date/range in the same sentence for every date-limited change, including dates present only in titles. Subsequent live output retained those dates. Prompt changes invalidate the shared cache.
