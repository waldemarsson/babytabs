#!/usr/bin/env bash
# Captures Settings, the edit sheet, Development, Log weight, sign-in and onboarding (SWF-27) as
# <output-dir>/<prefix>-<state>-<language>.png, for before/after comparisons.
#
#   BABYTABS_PORT=<port> docker compose -p <name> up -d      # from the repo root
#   BABYTABS_PORT=<port> COMPOSE_PROJECT_NAME=<name> \
#     ios/Mockups/scripts/capture-screens.sh <output-dir> <prefix> [languages, default en]
#
# Languages are comma-separated (`en,sv`). Copies baseline/ScreenCaptureTests.swift into
# BabyTabsUITests for this run only (removed on exit), runs it on a fresh iPhone 17 simulator and
# exports its screenshots. Seeds its own accounts; takes about a minute per language more than the
# walk, for request-code's rate limit. Not within a minute of another run.
set -euo pipefail

here=$(cd "$(dirname "$0")/.." && pwd)
repo=$(cd "$here/../.." && pwd)
out=${1:?usage: capture-screens.sh <output-dir> <prefix> [languages]}
prefix=${2:?usage: capture-screens.sh <output-dir> <prefix> [languages]}
languages=${3:-en}
mkdir -p "$out"
out=$(cd "$out" && pwd)
api=${BABYTABS_E2E_API_URL:-http://localhost:${BABYTABS_PORT:-8080}}
stamp=$(date +%s)
test_file="$repo/ios/BabyTabsUITests/ScreenCaptureTests.swift"
work=$(mktemp -d)
log="$work/backend.log"

udid=$(xcrun simctl create "capture-$stamp" "iPhone 17")
docker compose -f "$repo/docker-compose.yml" logs -f --no-log-prefix backend >"$log" 2>&1 &
logs_pid=$!
cleanup() {
  kill "$logs_pid" 2>/dev/null || true
  rm -f "$test_file"
  xcrun simctl shutdown "$udid" >/dev/null 2>&1 || true
  xcrun simctl delete "$udid"
}
trap cleanup EXIT

cp "$here/baseline/ScreenCaptureTests.swift" "$test_file"
xcrun simctl boot "$udid"
xcrun simctl bootstatus "$udid" >/dev/null
xcrun simctl ui "$udid" appearance dark
xcrun simctl status_bar "$udid" override --time 9:41 --batteryState charged --batteryLevel 100 \
  --cellularBars 4 --wifiBars 3 --dataNetwork wifi

export TEST_RUNNER_BABYTABS_E2E_API_URL="$api" TEST_RUNNER_BABYTABS_E2E_LOG="$log" \
  TEST_RUNNER_CAPTURE_LANGUAGES="$languages"
xcodebuild test -project "$repo/ios/BabyTabs.xcodeproj" -scheme BabyTabs \
  -destination "platform=iOS Simulator,id=$udid" -parallel-testing-enabled NO \
  -only-testing:BabyTabsUITests/ScreenCaptureTests -resultBundlePath "$work/capture.xcresult" -quiet \
  || echo "capture test failed: keeping the screenshots it took ($work/capture.xcresult)" >&2

xcrun xcresulttool export attachments --path "$work/capture.xcresult" --output-path "$work/attachments" >/dev/null
jq -r '.[].attachments[] | [.suggestedHumanReadableName, .exportedFileName] | @tsv' "$work/attachments/manifest.json" |
  while IFS=$'\t' read -r name file; do
    # "capture-<state>-<language>_0_<uuid>.png" → "<prefix>-<state>-<language>.png"
    [[ $name == capture-* ]] || continue
    state=${name#capture-}
    cp "$work/attachments/$file" "$out/$prefix-${state%%_*}.png"
  done
ls "$out" | grep "^$prefix-" | wc -l | xargs echo "screenshots:"
