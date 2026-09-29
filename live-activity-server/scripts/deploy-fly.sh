#!/usr/bin/env bash
# Deploy Live Activity push server to Fly.io (run from live-activity-server/).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

if ! command -v fly >/dev/null 2>&1; then
  echo "Install Fly CLI: brew install flyctl"
  exit 1
fi

if ! fly auth whoami >/dev/null 2>&1; then
  echo "Log in first (opens browser):"
  echo "  fly auth login"
  exit 1
fi

echo "→ fixture check"
npm run test:fixture

if ! fly status >/dev/null 2>&1; then
  echo "→ first-time app setup (creates Fly app from fly.toml)"
  fly launch --no-deploy --yes --copy-config --region yyz
fi

if [[ "${SKIP_FLY_SECRETS_REMINDER:-}" != "1" ]]; then
  echo ""
  echo "Reminder — set Fly secrets before first deploy (Vercel won't pull secret values):"
  echo "  https://vercel.com/harry-ux/go-tracker-live-activity/settings/environment-variables"
  echo "  Fly: https://fly.io/apps/$(grep '^app = ' fly.toml | sed 's/app = "\(.*\)"/\1/')/secrets"
  echo "  Re-run with SKIP_FLY_SECRETS_REMINDER=1 to hide this."
  echo ""
fi

echo "→ deploy"
fly deploy

APP="$(grep '^app = ' fly.toml | sed 's/app = "\(.*\)"/\1/')"
echo ""
echo "Done. Health: https://${APP}.fly.dev/health"
echo "Next: set LiveActivityPushBaseURL in Go Transit-Tracker-Info.plist to https://${APP}.fly.dev"
echo "Then disable cron-job.org for the old Vercel poll URL."
