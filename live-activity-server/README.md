# GO transit watch — Live Activity push server

ActivityKit push updater for closed-app Live Activity freshness. The iOS app registers per-activity push tokens; this service polls Metrolinx APIs and sends `apns-push-type: liveactivity` updates.

## Architecture

1. **App** — `Activity.request(..., pushType: .token)` + `pushTokenUpdates` → `POST /api/sessions`
2. **Cron** — `GET/POST /api/cron/poll` every minute. **Default (Hobby-safe):** one poll per hit (~60s closed-app). Optional `LA_CRON_AGGRESSIVE_FOLLOWUPS=1` adds **+15s / +30s / +45s** `waitUntil` follow-ups (~15s cadence; higher Fluid usage)
3. **APNs** — JWT-signed pushes with `aps.content-state` matching `TripReminderActivityAttributes.ContentState`

Local in-app polling remains the primary path while the app is awake. **BGAppRefresh is best-effort only** (opportunistic, often minutes apart). Closed-app freshness requires this server.

## Early saved trips and polling costs

Trips may register their Live Activity whenever they are saved. The shared poller
keeps these sessions queued and skips their live-feed fetches, APNs pushes and
session updates until 30 minutes before departure. The first scheduler tick at or
after that boundary starts polling without needing the app to reopen. An earlier
known departure opens the window earlier; a later delay does not suspend polling.

Poll results report `sessions` for trips currently due and `deferred` for early
saves. Future-only saves do not activate Vercel's aggressive follow-ups. Registration, regular scheduler/Redis reads and independent
favourite-alert polling still incur baseline usage.

## Deploy (Vercel)

Manual app announcements use the private `/api/announcements` page and a separate `ANNOUNCEMENT_ADMIN_SECRET` password. See [the operator guide](../docs/manual-app-announcements.md) for setup, audiences, and sending instructions.

The Vercel project uses **Root Directory** `live-activity-server` (for GitHub). Run the CLI from the **repo root**, not from inside `live-activity-server/` — otherwise you get *Root Directory "live-activity-server" does not exist*.

```bash
cd live-activity-server && npm install && cd ..
npx vercel link          # once, at repo root — select go-tracker-live-activity
./live-activity-server/scripts/deploy-production.sh
```

Or manually:

```bash
cd live-activity-server && npm run test:fixture && cd ..
npx vercel deploy --prod --yes
```

**Hobby plan:** Vercel cron is limited to once/day. This project uses an **external cron** (cron-job.org) to hit `/api/cron/poll` every minute; the handler then runs follow-ups at +15s / +30s / +45s. See `docs/go-live-live-activity-push.md`.

Set environment variables (see `.env.example`):

| Variable | Purpose |
|----------|---------|
| `LIVE_ACTIVITY_PUSH_SECRET` | Must match `LiveActivityPushSecret` in the iOS app Info.plist |
| `UPSTASH_REDIS_REST_URL` / `TOKEN` | Session store |
| `METROLINX_API_KEY` | Same Open Data key as the app |
| `APNS_KEY_ID`, `APNS_TEAM_ID`, `APNS_PRIVATE_KEY` | APNs Auth Key (.p8 contents) |
| `APNS_BUNDLE_ID` | `com.harryuxd.gotransittracker` |
| `APNS_ENV` | `sandbox` for debug builds, `production` for TestFlight/App Store |
| `LA_CRON_AGGRESSIVE_FOLLOWUPS` | `1` = 15s closed-app cadence (Pro). Omit / `0` = Hobby-safe (~1 poll/min) |
| `DATA_ISSUE_DISCORD_WEBHOOK_URL` | Discord webhook that receives rider data-issue reports (`/api/data-issues` returns 503 without it) |
| `QA_SHADOW` | `1` = run shadow-tracking QA from the cron (off when unset) |
| `QA_TRAIN_TRIPS_PER_DIRECTION` / `QA_BUS_ROUTES` / `QA_BUS_TRIPS_PER_ROUTE` / `QA_MAX_ACTIVE` / `QA_SEED` | Sampling knobs (defaults `2` / `16,40,47,96` / `1` per direction / `10` / empty) |
| `QA_DISCORD_SUMMARY` | `1` = post the end-of-night QA summary to `QA_DISCORD_WEBHOOK_URL` (falls back to `DATA_ISSUE_DISCORD_WEBHOOK_URL`) |

Deploy:

```bash
vercel deploy --prod
```

Update the app Info.plist:

- `LiveActivityPushBaseURL` → your Vercel URL
- `LiveActivityPushSecret` → same as `LIVE_ACTIVITY_PUSH_SECRET`

## ContentState contract

Golden fixture: `fixtures/content-state-tracking.json`

- Keys match Swift `CodingKeys` (camelCase)
- Dates are **seconds since 2001-01-01 UTC** (Swift `JSONEncoder` default)
- Combined static + dynamic payload must stay **under 4 KB**

Validate:

```bash
npm run test:fixture
```

## Push policy

- Skip identical content-state (no spam)
- Priority **10** — delay/platform/arrived/spine/status changes
- Priority **5** — minor clock tweaks
- Minimum ~12s between pushes per session
- Cron follow-ups at +15s / +30s / +45s (effective ~15s cadence when closed)

## API

### Endpoints

Vercel Hobby allows 12 functions; `tests/function-limit.test.ts` enforces it. The 11 in use: `alert-subscriptions`, `announcements`, `closures`, `cron/poll`, `data-issues`, `maps-token`, `qa/report`, `scheduled-starts`, `sessions`, `station-weather`, `stations` (which also serves `stations/history`).

### `GET /api/stations/history`

`?code=UN` adds the trains on that station's lines; `?trip=3205` returns that train. Public and read-only, with no request to the publisher. Without `own=1` it answers from the publisher's import only.

With `own=1` a response uses one source: the publisher while its import is current, else our own records (`source: "metrolinx-observations"`, `days`) once five usable days exist in the last 30, else the publisher's last copy marked stale. Own records omit `earlyCount` and `cancelledTrips` because they are unknown. Clients that send `own=1` must credit the returned `source`.

### `POST /api/sessions`

Bearer `LIVE_ACTIVITY_PUSH_SECRET`. Body mirrors `LiveActivityPushSessionClient.RegisterBody`.

### `POST /api/data-issues`

Bearer `LIVE_ACTIVITY_PUSH_SECRET`. Body mirrors `DataIssueReportClient.Report` (selected issues, rider notes,
summary fields, full trip snapshot, diagnostics log, optional `images: [{ data: <base64 JPEG> }]`). Forwarded to
`DATA_ISSUE_DISCORD_WEBHOOK_URL` as multipart (`payload_json` + `files[n]`): one embed plus `trip.json`,
`diagnostics.txt` and `screenshot-N.jpg` attachments (first screenshot is the embed image); mentions are disabled.
Images: JPEG only (checked by magic bytes), ≤4, ≤1 MB each, ≤2.5 MB total, request body ≤4.5 MB (413 above);
EXIF/XMP/comment segments are stripped server-side and filenames are server-generated. If Discord rejects a report
with screenshots, it is resent text-only and the embed notes the dropped count (`imagesDropped` in the response). Rate limited per client IP (8/hour)
and globally (300/day) when Redis is configured.

### `DELETE /api/sessions?sessionId=…`

Stops polling for a session (called on untrack / end).

### `GET /api/cron/poll`

External cron every minute (cron-job.org). Requires `Authorization: Bearer $CRON_SECRET`.
Each authorized call polls immediately, then schedules follow-ups at +15s / +30s / +45s while sessions are active.

### Shadow-tracking QA (`QA_SHADOW=1`)

Each service day (04:00 rollover) the cron samples trips from GO's timetable: `QA_TRAIN_TRIPS_PER_DIRECTION` per train
line-direction, spread over AM peak / midday / PM peak / evening and rotated by date, plus each configured bus route.
Outbound trips board at Union (platform cases); inbound ones board a third of the way in. Once a minute
(`lib/qa-runner.ts`, ≤ `QA_MAX_ACTIVE` trips, 20s budget, one fetch per feed per tick) it runs the real
`refreshTripSnapshot` → `buildContentState` → push decision for each trip from 30 min before departure to arrival
+ 10 min, without APNs, and records the state plus GO's raw glance / NextService / Union board / Schedule/Trip
observations. When a trip ends it is graded (`lib/qa-shadow.ts`): departed-early, departure-time-passed,
departure-prediction, next-stop-ahead, platform (incl. shared "5 & 6"), arrival-eta, delay-label, stale-updates,
ended-before-arrival, tracking-unavailable, bus-times-stale. Keys `qa:v1:*` expire after 14 days.

`GET /api/qa/report?day=YYYY-MM-DD[&trip=3760]` (Bearer `CRON_SECRET`) returns the summary and per-trip findings;
`trip` adds the tick timeline. Readable view: `CRON_SECRET=… npm run qa:report -- [--day …] [--trip …] [--json]`.

## Opted-in line and station alert notifications

`POST /api/alert-subscriptions` uses the same bearer authentication as session
registration. The body contains `installationID` (UUID), the ordinary APNs
`pushToken` (not an ActivityKit token), `environment`, selected `lineCodes` and
`stationCodes`, `enabled`, SHA-256 `deliveredFingerprints` for migration, and a
monotonically increasing `revision`. An opt-out can omit the token by sending
an empty string with `enabled: false`. Older in-flight registrations cannot
undo a newer preference change.

The shared poll runner fetches both Metrolinx alert feeds approximately once per
minute, including when there are no Live Activities. The authenticated Vercel
minute cron runs this path. Devices receive
ordinary `alert` pushes using the app bundle topic. APNs acceptance is recorded
in Redis to prevent repeats; failed pushes remain eligible for retry. Invalid
APNs tokens are removed, and subscription/delivery records expire after six
months without an app refresh. Concurrent cron invocations use a Redis lock.

The app requests an ordinary device token from `didFinishLaunchingWithOptions`
on every launch and again after notification permission changes. Preference
uploads use an iOS background task to finish if the app is immediately closed;
registration and HTTP failures retry. Token registration is separate from
permission to display notifications: unauthorized users remain opted out.

Authenticated `GET /api/alert-subscriptions` returns aggregate active,
production and sandbox subscription counts plus the latest active registration
time. It returns no device tokens or installation IDs. Registration logs show
enabled state and preference counts; poll logs include zero recipients and APNs
invalid-token status/reason so missing registrations are distinguishable from
provider failures.

Deploy this backend before installing the updated app. Keep the minute cron
active on Vercel even with no tracked trains. Verify a real-device launch logs
`Favourite alert APNs device registration succeeded` and
`Favourite alert subscription synced` with `enabled=1`. Then close the app and
verify a new matching alert produces a banner without opening the app. Confirm
opening it afterward doesn't replay the alert, and turning alerts off updates
the subscription to `enabled=0`. Simulator tests do not prove APNs delivery.

Validation: `npm run typecheck`, `npm run test:notifications`, and
`npm run test:fixture`.
