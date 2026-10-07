#!/usr/bin/env bash
# Deploy go-tracker-live-activity to Vercel production.
#
# Vercel project setting Root Directory = live-activity-server (for GitHub deploys).
# CLI uploads must run from the *repo root*, not from inside live-activity-server/.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SERVER_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
REPO_ROOT="$(cd "$SERVER_ROOT/.." && pwd)"

cd "$SERVER_ROOT"
npm run test:fixture

cd "$REPO_ROOT"

if [[ ! -f .vercel/project.json ]]; then
  echo ""
  echo "No .vercel/project.json at repo root."
  echo "One-time setup (pick existing project go-tracker-live-activity):"
  echo "  cd \"$REPO_ROOT\" && npx vercel link"
  echo ""
  exit 1
fi

echo "Deploying from repo root (Vercel Root Directory: live-activity-server)…"
npx vercel deploy --prod --yes --scope "${VERCEL_DEPLOY_SCOPE:-harry-ux}"

echo ""
echo "Production deploy submitted → https://vercel.com/harry-ux/go-tracker-live-activity/deployments"
echo "Env vars on the project are unchanged."
