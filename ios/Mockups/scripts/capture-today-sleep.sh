#!/usr/bin/env bash
# Builds the mockup app, captures the Today sleep set (SWF-77) on a fresh iPhone 17 simulator
# (dark; status bar at 21:47 asleep, 16:05 awake) and assembles its comparison sheet.
#
#   ios/Mockups/scripts/capture-today-sleep.sh <output-dir> [en|sv]
#
# Writes T-<variant>-<state>.png for the ten variants × two states and today-sleep.png (variants as
# rows, states as columns) to <output-dir>. Swedish by default. Creates its own simulator and
# deletes it on exit. Needs Xcode 27 with an iOS 27 runtime.
set -euo pipefail

here=$(cd "$(dirname "$0")/.." && pwd)
out=${1:?usage: capture-today-sleep.sh <output-dir> [en|sv]}
lang=${2:-sv}
mkdir -p "$out"
out=$(cd "$out" && pwd)
derived=${DERIVED_DATA:-$HOME/.cache/derived-data/babytabs-mockups}
bundle=com.narvallabs.babytabs.mockups

udid=$(xcrun simctl create "mockups-$(date +%s)" "iPhone 17")
trap 'xcrun simctl shutdown "$udid" >/dev/null 2>&1 || true; xcrun simctl delete "$udid"' EXIT
xcrun simctl boot "$udid"
xcrun simctl bootstatus "$udid" >/dev/null
xcrun simctl ui "$udid" appearance dark

xcodebuild build -project "$here/BabyTabsMockups.xcodeproj" -scheme BabyTabsMockups \
  -destination "platform=iOS Simulator,id=$udid" -derivedDataPath "$derived" -quiet
xcrun simctl install "$udid" "$derived/Build/Products/Debug-iphonesimulator/BabyTabsMockups.app"

for state in asleep awake; do
  time=16:05
  [ "$state" = asleep ] && time=21:47
  xcrun simctl status_bar "$udid" override --time "$time" --batteryState charged --batteryLevel 100 \
    --cellularBars 4 --wifiBars 3 --dataNetwork wifi
  for variant in current polish split card cardstart cardleft tapdone tapwait tapwindow strip; do
    xcrun simctl terminate "$udid" "$bundle" >/dev/null 2>&1 || true
    xcrun simctl launch "$udid" "$bundle" -direction T -screen "$variant-$state" -lang "$lang" >/dev/null
    # No ready signal from a launch: give the glass time to settle.
    sleep 3
    xcrun simctl io "$udid" screenshot "$out/T-$variant-$state.png" >/dev/null 2>&1
    echo "$out/T-$variant-$state.png"
  done
done

swift "$here/scripts/sheet.swift" "$out" "$out/today-sleep.png" \
  "Now=T-current,A · Small=T-polish,B · Medium=T-split,C · Sleep card=T-card,C1 · Window start=T-cardstart,C2 · Time left=T-cardleft,D · 24 h strip=T-strip" \
  "Asleep 21:47=asleep,Awake 16:05=awake"
