#!/usr/bin/env bash
# Builds the mockup app, captures all twelve mockups on a fresh iPhone 17 simulator (dark, status bar
# at 14:30 like the sample data) and assembles the 4×3 comparison sheet.
#
#   ios/Mockups/scripts/capture.sh <output-dir>
#
# Writes <A|B|C|D>-<today|breastfeed|charts>.png and comparison.png to <output-dir>. Creates its own
# simulator and deletes it on exit. Needs Xcode 27 with an iOS 27 runtime.
set -euo pipefail

here=$(cd "$(dirname "$0")/.." && pwd)
out=${1:?usage: capture.sh <output-dir>}
mkdir -p "$out"
out=$(cd "$out" && pwd)
derived=${DERIVED_DATA:-$HOME/.cache/derived-data/babytabs-mockups}
bundle=com.narvallabs.babytabs.mockups

udid=$(xcrun simctl create "mockups-$(date +%s)" "iPhone 17")
trap 'xcrun simctl shutdown "$udid" >/dev/null 2>&1 || true; xcrun simctl delete "$udid"' EXIT
xcrun simctl boot "$udid"
xcrun simctl bootstatus "$udid" >/dev/null
xcrun simctl ui "$udid" appearance dark
xcrun simctl status_bar "$udid" override --time 14:30 --batteryState charged --batteryLevel 100 \
  --cellularBars 4 --wifiBars 3 --dataNetwork wifi

xcodebuild build -project "$here/BabyTabsMockups.xcodeproj" -scheme BabyTabsMockups \
  -destination "platform=iOS Simulator,id=$udid" -derivedDataPath "$derived" -quiet
xcrun simctl install "$udid" "$derived/Build/Products/Debug-iphonesimulator/BabyTabsMockups.app"

for direction in A B C D; do
  for screen in today breastfeed charts; do
    xcrun simctl terminate "$udid" "$bundle" >/dev/null 2>&1 || true
    xcrun simctl launch "$udid" "$bundle" -direction "$direction" -screen "$screen" >/dev/null
    # No ready signal from a launch: give sheets and glass time to settle.
    sleep 4
    xcrun simctl io "$udid" screenshot "$out/$direction-$screen.png" >/dev/null
    echo "$out/$direction-$screen.png"
  done
done

swift "$here/scripts/sheet.swift" "$out" "$out/comparison.png" \
  "A′ · System (compact)=A,B′ · Current (native)=B,C′ · Timeline-first=C,D · B′ × C′=D" "Today=today,Breastfeed=breastfeed,Charts=charts"
