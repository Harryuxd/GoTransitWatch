#!/usr/bin/env bash
# Increments CURRENT_PROJECT_VERSION across the Xcode project (app + extensions).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PBXPROJ="$ROOT/Go Transit-Tracker.xcodeproj/project.pbxproj"

if [[ ! -f "$PBXPROJ" ]]; then
  echo "bump-ios-build-number: missing $PBXPROJ" >&2
  exit 1
fi

current="$(
  grep -E 'CURRENT_PROJECT_VERSION = [0-9]+;' "$PBXPROJ" \
    | sed -E 's/.*CURRENT_PROJECT_VERSION = ([0-9]+);/\1/' \
    | sort -n \
    | tail -1
)"

if [[ -z "$current" ]]; then
  echo "bump-ios-build-number: could not read CURRENT_PROJECT_VERSION" >&2
  exit 1
fi

new=$((current + 1))

if [[ "$(uname)" == "Darwin" ]]; then
  sed -i '' -E "s/CURRENT_PROJECT_VERSION = [0-9]+;/CURRENT_PROJECT_VERSION = ${new};/g" "$PBXPROJ"
else
  sed -i -E "s/CURRENT_PROJECT_VERSION = [0-9]+;/CURRENT_PROJECT_VERSION = ${new};/g" "$PBXPROJ"
fi

echo "bump-ios-build-number: ${current} → ${new}"
