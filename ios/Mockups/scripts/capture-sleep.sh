#!/usr/bin/env bash
# Builds the mockup app, captures the Sleep Refresh set (SWF-76) on a fresh iPhone 17 simulator
# (dark, status bar at 14:30, or 03:00 for the night capture) and assembles its overview sheets.
#
#   ios/Mockups/scripts/capture-sleep.sh <output-dir>
#
# Writes S-<screen>.png for the 16 screens, S-<screen>-sv.png for the 3 Swedish ones, and
# sleep-refresh.png (1–13), sleep-refresh-later.png (14–16) and sleep-refresh-sv.png to
# <output-dir>. Creates its own simulator and deletes it on exit. Needs Xcode 27 with an iOS 27
# runtime.
set -euo pipefail

here=$(cd "$(dirname "$0")/.." && pwd)
out=${1:?usage: capture-sleep.sh <output-dir>}
mkdir -p "$out"
out=$(cd "$out" && pwd)
derived=${DERIVED_DATA:-$HOME/.cache/derived-data/babytabs-mockups}
bundle=com.narvallabs.babytabs.mockups

# `status_bar --time` rejects some HH:MM values (03:00, 13:00) but takes an ISO date; this one is
# 03:00 on the sample Saturday in the Mac's time zone.
night=$(date -u -r "$(date -j -f '%Y-%m-%d %H:%M:%S' '2025-12-06 03:00:00' +%s)" +%Y-%m-%dT%H:%M:%S.000Z)

udid=$(xcrun simctl create "mockups-$(date +%s)" "iPhone 17")
trap 'xcrun simctl shutdown "$udid" >/dev/null 2>&1 || true; xcrun simctl delete "$udid"' EXIT
xcrun simctl boot "$udid"
xcrun simctl bootstatus "$udid" >/dev/null
xcrun simctl ui "$udid" appearance dark

xcodebuild build -project "$here/BabyTabsMockups.xcodeproj" -scheme BabyTabsMockups \
  -destination "platform=iOS Simulator,id=$udid" -derivedDataPath "$derived" -quiet
xcrun simctl install "$udid" "$derived/Build/Products/Debug-iphonesimulator/BabyTabsMockups.app"

# capture <screen> [lang]
capture() {
  local time=14:30 file="S-$1"
  [ "$1" = today-night ] && time=$night
  [ -n "${2:-}" ] && file="$file-$2"
  xcrun simctl status_bar "$udid" override --time "$time" --batteryState charged --batteryLevel 100 \
    --cellularBars 4 --wifiBars 3 --dataNetwork wifi
  xcrun simctl terminate "$udid" "$bundle" >/dev/null 2>&1 || true
  xcrun simctl launch "$udid" "$bundle" -direction S -screen "$1" ${2:+-lang "$2"} >/dev/null
  # No ready signal from a launch: give sheets and glass time to settle.
  sleep 4
  xcrun simctl io "$udid" screenshot "$out/$file.png" >/dev/null 2>&1
  echo "$out/$file.png"
}

screens=(today-awake today-menu today-asleep today-night sleep-running sleep-past plan-strip plan-ring plan-whatif
  charts-pattern charts-totals settings lock-reminders later-live later-widgets later-noise)
for screen in "${screens[@]}"; do capture "$screen"; done
for screen in today-awake plan-strip charts-pattern; do capture "$screen" sv; done

swift "$here/scripts/sheet.swift" "$out" "$out/sleep-refresh.png" --tiles 5 \
  "1 · Today=S-today-awake,2 · Sleep menu=S-today-menu,3 · Nap running=S-today-asleep,4 · Ultra-Dim 03:00=S-today-night,5 · Running sleep=S-sleep-running,6 · Log past sleep=S-sleep-past,7 · Plan A · strip=S-plan-strip,8 · Plan B · ring=S-plan-ring,9 · Compare / what if=S-plan-whatif,10 · Sleep pattern=S-charts-pattern,11 · Night vs naps=S-charts-totals,12 · Settings=S-settings,13 · Reminders=S-lock-reminders"
swift "$here/scripts/sheet.swift" "$out" "$out/sleep-refresh-later.png" --tiles 3 \
  "14 · Live Activity (Preview)=S-later-live,15 · Widgets (Preview)=S-later-widgets,16 · Noise player (Preview)=S-later-noise"
swift "$here/scripts/sheet.swift" "$out" "$out/sleep-refresh-sv.png" --tiles 2 \
  "Today · en=S-today-awake,Today · sv=S-today-awake-sv,Sleep plan · en=S-plan-strip,Sleep plan · sv=S-plan-strip-sv,Charts · en=S-charts-pattern,Charts · sv=S-charts-pattern-sv"
