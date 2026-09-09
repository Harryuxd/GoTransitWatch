#!/usr/bin/env bash
# Poll active Live Activity sessions. Hit once per minute via cron-job.org;
# the Vercel handler also schedules +15s / +30s / +45s follow-ups for ~15s Island cadence.
#
# Usage:
#   CRON_SECRET=... ./scripts/setup-external-cron.sh https://go-tracker-live-activity.vercel.app
#
# Free option: https://cron-job.org → create job:
#   URL: https://YOUR-DEPLOYMENT.vercel.app/api/cron/poll
#   Schedule: every 1 minute (handler adds 15s follow-ups)
#   Header: Authorization: Bearer YOUR_CRON_SECRET

set -euo pipefail

BASE_URL="${1:-https://go-tracker-live-activity.vercel.app}"
SECRET="${CRON_SECRET:-}"

if [[ -z "$SECRET" ]]; then
  echo "Set CRON_SECRET (same value as Vercel env CRON_SECRET)."
  echo "Generate one: openssl rand -hex 24"
  exit 1
fi

echo "Smoke-testing poll endpoint..."
curl -sf -H "Authorization: Bearer ${SECRET}" "${BASE_URL}/api/cron/poll"
echo ""
echo "OK — register this URL on cron-job.org (every 1 min; server adds +30s tick):"
echo "  ${BASE_URL}/api/cron/poll"
echo "  Header: Authorization: Bearer ${SECRET}"
