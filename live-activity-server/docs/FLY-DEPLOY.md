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
2. Update plist **LiveActivityPushBaseURL** to Fly (or keep Vercel — see hybrid below).
3. Leave Vercel deployed with **the same Upstash + APNs secrets** as Fly.
4. Choose **Fly-only**, **Vercel cron only**, or **hybrid** (recommended until Fly billing is 24/7).

## Hybrid: Fly + Vercel cron (recommended during trial / as backup)

Both hosts can share **one Upstash database**. The app registers sessions via **one** base URL; either host can poll Redis and send APNs.

| Piece | Role |
|--------|------|
| **iOS `LiveActivityPushBaseURL`** | `https://go-tracker-live-activity.fly.dev` (register + unregister) |
| **Fly internal scheduler** | ~**15s** updates while the machine is **running** |
| **cron-job.org → Vercel** | `GET https://go-tracker-live-activity.vercel.app/api/cron/poll` every **1 min** with `Authorization: Bearer $CRON_SECRET` |
| **Vercel env** | Mirror Fly: Upstash, `LIVE_ACTIVITY_PUSH_SECRET`, APNs (`KNP228BUVP` + matching `APNS_ENV`) |

**Why:** Fly **trial** stops the VM after ~**5 minutes** with no card — the 15s loop dies and closed-app updates stop. Vercel cron keeps **~1/min** polling even when Fly is asleep, which matches “it worked when I enabled cron again.”

**Costs when both are active:** extra Metrolinx + Upstash commands (Fly every 15s + Vercel once/min). Push dedupe uses Redis `lastPushedAt` / policy, but polls still run. After Fly has a card and stays up 24/7, you can **disable cron-job.org** again for ~15s-only cadence.

**Do not** set `LA_CRON_AGGRESSIVE_FOLLOWUPS=1` on Vercel while Fly is on 15s — that stacks `waitUntil` follow-ups on top of Fly.

**Fly `/api/cron/poll`:** with `FLY_APP_NAME` set, external hits run **one** poll cycle and return (`mode: fly-internal`); cron-job.org should target **Vercel**, not Fly, for the backup minute tick.

### Hybrid checklist

1. Vercel Production env = same secrets as Fly (especially Upstash + APNs key **KNP228BUVP**, `APNS_ENV=sandbox` for Xcode / `production` for TestFlight).
2. cron-job.org job **enabled** → Vercel poll URL + `CRON_SECRET`.
3. Fly deployed + secrets; add **billing** when ready for 15s without gaps.
4. App plist → Fly URL; push secret unchanged on both sides.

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
