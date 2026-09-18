#!/usr/bin/env bash
# Prints an xcodebuild -destination value for an available iPhone simulator.
set -euo pipefail

if [[ -n "${IOS_TEST_DESTINATION:-}" ]]; then
  echo "$IOS_TEST_DESTINATION"
  exit 0
fi

# Prefer UDID — avoids "OS:latest" resolution failures on CI.
for name in "iPhone 16" "iPhone 15" "iPhone 14" "iPhone SE (3rd generation)"; do
  line="$(xcrun simctl list devices available 2>/dev/null | grep -F "${name}" | head -1 || true)"
  if [[ -n "$line" ]]; then
    udid="$(sed -nE 's/.*\(([0-9A-Fa-f-]{36})\).*/\1/p' <<< "$line" | head -1)"
    if [[ -n "$udid" ]]; then
      echo "platform=iOS Simulator,id=${udid}"
      exit 0
    fi
  fi
done

echo "generic/platform=iOS Simulator"
