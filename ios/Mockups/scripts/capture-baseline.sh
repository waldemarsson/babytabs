#!/usr/bin/env bash
# Captures the current app on Today, a running Breastfeed and Charts (Sleep, 7 days) from seeded
# data, as the mockups' baseline, and lays them out as one 1×3 sheet.
#
#   BABYTABS_PORT=<port> docker compose -p <name> up -d      # from the repo root
#   BABYTABS_PORT=<port> COMPOSE_PROJECT_NAME=<name> ios/Mockups/scripts/capture-baseline.sh <output-dir>
#
# Seeds two fresh accounts (ios/scripts/seed-today.sh, seed-charts.sh), copies
# baseline/BaselineCaptureTests.swift into BabyTabsUITests for this run only (removed on exit),
# runs it on a fresh iPhone 17 simulator and exports its screenshots. Run from 04:00 Stockholm
# (seed-today.sh), and not within a minute of another run (request-code rate limit).
set -euo pipefail

here=$(cd "$(dirname "$0")/.." && pwd)
repo=$(cd "$here/../.." && pwd)
out=${1:?usage: capture-baseline.sh <output-dir>}
mkdir -p "$out"
out=$(cd "$out" && pwd)
api=${BABYTABS_E2E_API_URL:-http://localhost:${BABYTABS_PORT:-8080}}
stamp=$(date +%s)
test_file="$repo/ios/BabyTabsUITests/BaselineCaptureTests.swift"
work=$(mktemp -d)
log="$work/backend.log"

udid=$(xcrun simctl create "baseline-$stamp" "iPhone 17")
docker compose -f "$repo/docker-compose.yml" logs -f --no-log-prefix backend >"$log" 2>&1 &
logs_pid=$!
cleanup() {
  kill "$logs_pid" 2>/dev/null || true
  rm -f "$test_file"
  xcrun simctl shutdown "$udid" >/dev/null 2>&1 || true
  xcrun simctl delete "$udid"
}
trap cleanup EXIT

today=$("$repo/ios/scripts/seed-today.sh" "baseline-a-$stamp@example.com" "baseline-b-$stamp@example.com")
"$repo/ios/scripts/seed-charts.sh" "baseline-charts-$stamp@example.com" >/dev/null
# The seeds spent three of request-code's five a minute; the test needs three more.
sleep 60

cp "$here/baseline/BaselineCaptureTests.swift" "$test_file"
xcrun simctl boot "$udid"
xcrun simctl bootstatus "$udid" >/dev/null
xcrun simctl ui "$udid" appearance dark
xcrun simctl status_bar "$udid" override --batteryState charged --batteryLevel 100 \
  --cellularBars 4 --wifiBars 3 --dataNetwork wifi

export TEST_RUNNER_BABYTABS_E2E_API_URL="$api" TEST_RUNNER_BABYTABS_E2E_LOG="$log" \
  TEST_RUNNER_BASELINE_TODAY_EMAIL="baseline-a-$stamp@example.com" \
  TEST_RUNNER_BASELINE_TODAY_BABY_ID="$(jq -r .babyId <<<"$today")" \
  TEST_RUNNER_BASELINE_CHARTS_EMAIL="baseline-charts-$stamp@example.com"
xcodebuild test -project "$repo/ios/BabyTabs.xcodeproj" -scheme BabyTabs \
  -destination "platform=iOS Simulator,id=$udid" -parallel-testing-enabled NO \
  -only-testing:BabyTabsUITests/BaselineCaptureTests -resultBundlePath "$work/baseline.xcresult" -quiet

xcrun xcresulttool export attachments --path "$work/baseline.xcresult" --output-path "$work/attachments" >/dev/null
for name in today breastfeed charts; do
  file=$(jq -r --arg n "baseline-$name" '.[].attachments[] | select(.suggestedHumanReadableName | startswith($n)) | .exportedFileName' "$work/attachments/manifest.json")
  cp "$work/attachments/$file" "$out/current-$name.png"
done
swift "$here/scripts/sheet.swift" "$out" "$out/baseline.png" "Current=current" \
  "Today=today,Breastfeed=breastfeed,Charts=charts"
