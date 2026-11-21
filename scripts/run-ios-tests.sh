#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PROJECT="$ROOT/Go Transit-Tracker.xcodeproj"
SCHEME="Go Transit-Tracker"
chmod +x "$ROOT/scripts/ios-test-destination.sh"
DEST="$(ROOT="$ROOT" "$ROOT/scripts/ios-test-destination.sh")"

echo "==> Localization catalog check"
node "$ROOT/scripts/check-localization.mjs"
echo "==> Live Activity server fixture"
(cd "$ROOT/live-activity-server" && npm run test:fixture)
echo "==> iOS unit + UI tests ($DEST)"
xcodebuild test \
  -project "$PROJECT" \
  -scheme "$SCHEME" \
  -destination "$DEST" \
  -only-testing:"Go Transit-TrackerTests" \
  -only-testing:"Go Transit-TrackerUITests" \
  CODE_SIGNING_ALLOWED=NO
