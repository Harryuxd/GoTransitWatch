#!/usr/bin/env bash
# Prints an xcodebuild -destination value for an available iPhone simulator.
set -euo pipefail

if [[ -n "${IOS_TEST_DESTINATION:-}" ]]; then
  echo "$IOS_TEST_DESTINATION"
  exit 0
fi

# Newest first — CI images vary; fall back to generic simulator.
for name in "iPhone 16" "iPhone 15" "iPhone 14" "iPhone SE (3rd generation)"; do
  if xcrun simctl list devices available 2>/dev/null | grep -F "${name} (" -q; then
    echo "platform=iOS Simulator,name=${name}"
    exit 0
  fi
done

echo "generic/platform=iOS Simulator"
