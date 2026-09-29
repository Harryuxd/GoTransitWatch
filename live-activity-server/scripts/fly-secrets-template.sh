#!/usr/bin/env bash
# Paste real values from Vercel → go-tracker-live-activity → Production env, then run:
#   cd live-activity-server && ./scripts/fly-secrets-template.sh
#
# APNS_PRIVATE_KEY: paste full .p8 contents OR run:
#   fly secrets set APNS_PRIVATE_KEY="$(cat ~/path/to/AuthKey_XXXXX.p8)"
set -euo pipefail

: "${LIVE_ACTIVITY_PUSH_SECRET:?Set LIVE_ACTIVITY_PUSH_SECRET (same as LiveActivityPushSecret in Info.plist)}"
: "${UPSTASH_REDIS_REST_URL:?Set UPSTASH_REDIS_REST_URL}"
: "${UPSTASH_REDIS_REST_TOKEN:?Set UPSTASH_REDIS_REST_TOKEN}"
: "${METROLINX_API_KEY:?Set METROLINX_API_KEY}"
: "${APNS_KEY_ID:?Set APNS_KEY_ID}"
: "${APNS_TEAM_ID:?Set APNS_TEAM_ID}"
: "${APNS_PRIVATE_KEY:?Set APNS_PRIVATE_KEY}"
: "${APNS_BUNDLE_ID:=com.harryuxd.gotransittracker}"
: "${APNS_ENV:=production}"

fly secrets set \
  "LIVE_ACTIVITY_PUSH_SECRET=${LIVE_ACTIVITY_PUSH_SECRET}" \
  "UPSTASH_REDIS_REST_URL=${UPSTASH_REDIS_REST_URL}" \
  "UPSTASH_REDIS_REST_TOKEN=${UPSTASH_REDIS_REST_TOKEN}" \
  "METROLINX_API_KEY=${METROLINX_API_KEY}" \
  "APNS_KEY_ID=${APNS_KEY_ID}" \
  "APNS_TEAM_ID=${APNS_TEAM_ID}" \
  "APNS_PRIVATE_KEY=${APNS_PRIVATE_KEY}" \
  "APNS_BUNDLE_ID=${APNS_BUNDLE_ID}" \
  "APNS_ENV=${APNS_ENV}"

echo "Optional: fly secrets set CRON_SECRET=...  (only if you still hit /api/cron/poll manually)"
