#!/bin/bash
# CI only: builds the app and tests, then boots the iPhone 17 / iOS 27.2 simulator and waits until
# it has booted. In this order, not overlapped: on the 3-vCPU runner they slow each other down
# (build+boot ~400 s overlapped vs ~280 s in turn), and a compile error fails before the boot.
# Booting it ourselves before testing avoids xcodebuild's 120 s "lockdown" timeout on a simulator
# that is still starting. Exports UDID to later steps.
set -euo pipefail

udid=$(xcrun simctl list devices available --json | jq -r '
  .devices["com.apple.CoreSimulator.SimRuntime.iOS-27-2"] // []
  | map(select(.name == "iPhone 17" and .isAvailable)) | .[0].udid // empty')
if [ -z "$udid" ]; then
  echo "::error::No available iPhone 17 simulator on iOS 27.2"
  exit 1
fi

# The generic simulator, so the build never waits on a device; ARCHS=arm64, because a generic
# build would also compile x86_64 for nothing.
start=$SECONDS
xcodebuild build-for-testing \
  -project ios/BabyTabs.xcodeproj \
  -scheme BabyTabs \
  -destination "generic/platform=iOS Simulator" \
  ARCHS=arm64 \
  -quiet
echo "Built in $((SECONDS - start)) s"

# Exported only now: the shutdown step runs only once there is a simulator to shut down.
echo "UDID=$udid" >> "$GITHUB_ENV"
start=$SECONDS
xcrun simctl boot "$udid" || true
xcrun simctl bootstatus "$udid" -b
echo "Booted in $((SECONDS - start)) s"
