# Deploy Live Activity server on Fly.io

Same Metrolinx + APNs logic as Vercel. Fly runs an **always-on** Node process with a **15s poll loop** while sessions exist (60s when idle) — no Vercel Fluid, no cron-job.org required.

## Prerequisites

- [Fly CLI](https://fly.io/docs/hands-on/install-flyctl/) (`fly auth login`)
- Existing **Upstash Redis** + **APNs** + **Metrolinx** credentials (same as `.env.example`)
- Fly app name in `fly.toml` (default `go-tracker-live-activity`) — change if taken

## One-time setup

```bash
cd live-activity-server
npm install
fly launch --no-deploy   # link app, keep fly.toml; say no to Postgres/Redis add-ons
```

Set secrets (paste values; `APNS_PRIVATE_KEY` = full `.p8` contents):

```bash
fly secrets set \
  LIVE_ACTIVITY_PUSH_SECRET='…' \
  UPSTASH_REDIS_REST_URL='…' \
  UPSTASH_REDIS_REST_TOKEN='…' \
  METROLINX_API_KEY='…' \
  APNS_KEY_ID='…' \
  APNS_TEAM_ID='…' \
  APNS_PRIVATE_KEY='…' \
  APNS_BUNDLE_ID='com.harryuxd.gotransittracker' \
  APNS_ENV='production'
```

Optional: `CRON_SECRET` if you still want to hit `/api/cron/poll` manually.

## Deploy

```bash
cd live-activity-server
npm run test:fixture
fly deploy
```

Health: `curl https://<your-app>.fly.dev/health`

## iOS app

Point **LiveActivityPushBaseURL** in Info.plist to:

`https://<your-app>.fly.dev`

(same path shape: `/api/sessions`, unchanged secret.)

## Cutover checklist

1. Deploy Fly and smoke-test register + track with app in background.
2. **Disable cron-job.org** job for the old Vercel URL (avoid double polling).
3. Update plist base URL to Fly.
4. Leave Vercel deployed as rollback until Fly is stable.

## Local dev (scheduler on)

```bash
cd live-activity-server
cp .env.example .env.local   # fill secrets
npm run dev
```

## Cost notes

- `auto_stop_machines = "off"` and `min_machines_running = 1` keep the 15s loop alive (~shared-cpu-1x).
- Fly free allowance changes over time; expect **~$0–5/mo** vs Vercel Pro for this workload.
- **APNs remains free** from Apple.
