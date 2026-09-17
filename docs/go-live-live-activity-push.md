# Go live — Live Activity push server

Production URL: **https://go-tracker-live-activity.vercel.app**

Vercel project: [harry-ux/go-tracker-live-activity](https://vercel.com/harry-ux/go-tracker-live-activity)

---

## Already done

| Item | Status |
|------|--------|
| Vercel project linked + deployed | ✅ |
| `LiveActivityPushBaseURL` in Info.plist | ✅ `https://go-tracker-live-activity.vercel.app` |
| `LiveActivityPushSecret` in Info.plist + Vercel | ✅ (same value on both sides) |
| `METROLINX_API_KEY`, `APNS_BUNDLE_ID`, `APNS_ENV=sandbox` on Vercel | ✅ |
| `CRON_SECRET` on Vercel | ✅ |

---

## You still need (3 steps)

### 1. Upstash Redis (session store) — ~5 min

The server cannot store push tokens until Redis is connected.

1. Open [console.upstash.com](https://console.upstash.com) → **Create database** (free tier is fine, region close to `iad1`).
2. Copy **REST URL** and **REST TOKEN**.
3. In [Vercel → go-tracker-live-activity → Settings → Environment Variables](https://vercel.com/harry-ux/go-tracker-live-activity/settings/environment-variables), add for **Production**:
   - `UPSTASH_REDIS_REST_URL`
   - `UPSTASH_REDIS_REST_TOKEN`
4. **Redeploy** (Vercel → Deployments → ⋯ → Redeploy, or run `npx vercel deploy --prod` from `live-activity-server/`).

Verify:

```bash
curl -s -X POST "https://go-tracker-live-activity.vercel.app/api/sessions" \
  -H "Authorization: Bearer YOUR_PUSH_SECRET" \
  -H "Content-Type: application/json" \
  -d @fixtures/register-smoke.json
# Expect: {"ok":true,"sessionID":"smoke-test"}
```

*(Use the push secret from Info.plist `LiveActivityPushSecret`.)*

---

### 2. APNs Auth Key (.p8) — ~10 min

ActivityKit push requires an Apple Push Notifications key.

1. [Apple Developer → Keys](https://developer.apple.com/account/resources/authkeys/list) → **+** → enable **Apple Push Notifications service (APNs)** → Download `.p8` (**one-time download**).
2. Note **Key ID** and your **Team ID** (Membership details).
3. Add to Vercel **Production** env:
   - `APNS_KEY_ID` — e.g. `AB12CD34EF`
   - `APNS_TEAM_ID` — e.g. `XXXXXXXXXX`
   - `APNS_PRIVATE_KEY` — full `.p8` file contents (paste including `-----BEGIN PRIVATE KEY-----` lines; newlines as `\n` or literal multiline)
4. Confirm [App ID](https://developer.apple.com/account/resources/identifiers/list) `com.harryuxd.gotransittracker` has **Push Notifications** enabled.
5. Redeploy.

**Debug builds from Xcode** → keep `APNS_ENV=sandbox` (already set).

**TestFlight / App Store** → set `APNS_ENV=production` on Vercel and change entitlements `aps-environment` to `production`.

---

### 3. External cron (Hobby plan) — ~5 min

Vercel Hobby cannot run `* * * * *` cron. Use a free external pinger instead:

1. Sign up at [cron-job.org](https://console.cron-job.org) (free).
2. Create job:
   - **URL:** `https://go-tracker-live-activity.vercel.app/api/cron/poll`
   - **Schedule:** every **1 minute** (platform minimum)
   - **Request method:** GET
   - **Headers:** `Authorization: Bearer YOUR_CRON_SECRET`
3. Cron secret is stored in Vercel as `CRON_SECRET`. To view it: Vercel dashboard → Environment Variables, or re-set with `openssl rand -hex 24`.

**Hobby-safe (default):** each cron hit runs **one** poll cycle and exits — closed-app updates about **once per minute** (much lower Fluid / GB-Hr usage).

**Optional Pro / high-budget:** set Vercel env `LA_CRON_AGGRESSIVE_FOLLOWUPS=1` to restore follow-ups at **+15s / +30s / +45s** (`waitUntil` + `maxDuration: 60`) for ~15s closed-app cadence.

Do **not** set `LA_CRON_AGGRESSIVE_FOLLOWUPS` on Hobby unless you accept the usage spike.

---

## End-to-end test

1. Build & run on a **physical iPhone** (Live Activities + push tokens don’t work reliably on Simulator).
2. Track a GO trip (Pro feature).
3. In Xcode console, look for: `[LiveActivityPush] token registered for track-…`
4. Force-quit the app.
5. Wait 2–5 minutes — Dynamic Island should still show delay/platform updates.
6. Untrack — Live Activity ends and server session is deleted.

---

## Troubleshooting

| Symptom | Likely cause |
|---------|----------------|
| No `token registered` log | `LiveActivityPushSecret` mismatch or server unreachable |
| `register failed: HTTP 500` | Upstash env vars missing — complete step 1 |
| Token registers but Island freezes when app killed | Cron not running (step 3) or APNs not configured (step 2) |
| Works in debug, fails on TestFlight | `APNS_ENV` still `sandbox` — switch to `production` |

Vercel logs: [Deployments → Functions](https://vercel.com/harry-ux/go-tracker-live-activity)

---

## Production checklist (TestFlight / App Store)

- [ ] `APNS_ENV=production` on Vercel
- [ ] `aps-environment` → `production` in `Go Transit-Tracker.entitlements`
- [ ] Push Notifications capability enabled on App ID
- [ ] Regenerate provisioning profiles after entitlement change
