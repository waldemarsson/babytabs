#!/bin/bash
# CI only: builds the app and TEST_PLAN's tests, then boots the simulator ci-resolve-simulator.sh
# picks and waits until it has booted. In this order, not overlapped: on the 3-vCPU runner they slow each
# other down (build+boot ~400 s overlapped vs ~280 s in turn), and a compile error fails before
# the boot.
# Booting it ourselves before testing avoids xcodebuild's 120 s "lockdown" timeout on a simulator
# that is still starting. Exports UDID to later steps; prints it instead when run locally, without
# GITHUB_ENV.
set -euo pipefail

udid=$("$(dirname "$0")/ci-resolve-simulator.sh")

# The generic simulator, so the build never waits on a device; ARCHS=arm64, because a generic
# build would also compile x86_64 for nothing.
start=$SECONDS
xcodebuild build-for-testing \
  -project ios/BabyTabs.xcodeproj \
  -scheme BabyTabs \
  -testPlan "$TEST_PLAN" \
  -destination "generic/platform=iOS Simulator" \
  ARCHS=arm64 \
  -quiet
echo "Built in $((SECONDS - start)) s"

# Exported only now: the shutdown step runs only once there is a simulator to shut down.
if [ -n "${GITHUB_ENV:-}" ]; then
  echo "UDID=$udid" >> "$GITHUB_ENV"
else
  echo "UDID=$udid"
fi
start=$SECONDS
xcrun simctl boot "$udid" || true
xcrun simctl bootstatus "$udid" -b
echo "Booted in $((SECONDS - start)) s"
