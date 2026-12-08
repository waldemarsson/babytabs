#!/bin/bash
# CI only: builds the app and tests for the iPhone 17 / iOS 27.2 simulator while it cold-boots,
# then waits until it has booted, so the ~3 min boot overlaps the build instead of following it.
# Booting it ourselves before testing also avoids xcodebuild's 120 s "lockdown" timeout on a
# simulator that is still starting. Exports UDID to later steps.
set -euo pipefail

udid=$(xcrun simctl list devices available --json | jq -r '
  .devices["com.apple.CoreSimulator.SimRuntime.iOS-27-2"] // []
  | map(select(.name == "iPhone 17" and .isAvailable)) | .[0].udid // empty')
if [ -z "$udid" ]; then
  echo "::error::No available iPhone 17 simulator on iOS 27.2"
  exit 1
fi
echo "UDID=$udid" >> "$GITHUB_ENV"

# Detached from the step's stdio, or the step waits on the open descriptors; fails harmlessly
# when the simulator is already booted.
(xcrun simctl boot "$udid" </dev/null >/dev/null 2>&1 || true) &

xcodebuild build-for-testing \
  -project ios/BabyTabs.xcodeproj \
  -scheme BabyTabs \
  -destination "platform=iOS Simulator,id=$udid" \
  -quiet

xcrun simctl bootstatus "$udid" -b
