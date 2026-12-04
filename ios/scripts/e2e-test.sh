#!/usr/bin/env bash
# Runs the XCUITests that need the local backend (ios/BabyTabsUITests/E2E*.swift).
#
#   docker compose up -d                 # from the repo root; API on http://localhost:8080
#   ios/scripts/e2e-test.sh [xcodebuild args, e.g. -derivedDataPath …]
#
# The tests read their login codes from the backend log, which this script follows into a file
# the test runner can read (simulator processes see the Mac's file system). The backend never
# returns a code in a response.
#
# Environment:
#   BABYTABS_E2E_API_URL  the API (default http://localhost:${BABYTABS_PORT:-8080})
#   COMPOSE_PROJECT_NAME  as for docker compose, when the backend runs under another project name
#   DESTINATION           xcodebuild destination (default iPhone 17, iOS 27.2)
#   RESULTS_DIR           where to write e2e.xcresult, e2e-today.xcresult, e2e-sleep.xcresult,
#                         e2e-log.xcresult and e2e-rate-limit.xcresult (default: none)
#
# Request-code is limited to 5 per minute per IP: the script waits a minute before each class after
# the first, so every class starts with a fresh budget, and runs the rate-limit test last. Re-running within a minute of a previous run can fail on 429.
set -euo pipefail

repo=$(cd "$(dirname "$0")/../.." && pwd)
api=${BABYTABS_E2E_API_URL:-http://localhost:${BABYTABS_PORT:-8080}}
destination=${DESTINATION:-platform=iOS Simulator,name=iPhone 17,OS=27.2}

if ! curl -fsS "$api/api/v1/health/live" >/dev/null; then
  echo "No backend at $api: run 'docker compose up -d' in $repo first." >&2
  exit 1
fi

log_dir=$(mktemp -d)
log="$log_dir/backend.log"
docker compose -f "$repo/docker-compose.yml" logs -f --no-log-prefix backend >"$log" 2>&1 &
logs_pid=$!
trap 'kill "$logs_pid" 2>/dev/null || true; rm -rf "$log_dir"' EXIT

common=(-project "$repo/ios/BabyTabs.xcodeproj" -scheme BabyTabs -destination "$destination" -parallel-testing-enabled NO)
result() { if [[ -n "${RESULTS_DIR:-}" ]]; then echo "-resultBundlePath" "$RESULTS_DIR/$1.xcresult"; fi; }

xcodebuild build-for-testing "${common[@]}" "$@"

export TEST_RUNNER_BABYTABS_E2E_API_URL="$api" TEST_RUNNER_BABYTABS_E2E_LOG="$log"
status=0
# shellcheck disable=SC2046 # result() is empty or two words on purpose
xcodebuild test-without-building "${common[@]}" -only-testing:BabyTabsUITests/E2ETests $(result e2e) "$@" || status=$?
sleep 60
# shellcheck disable=SC2046
xcodebuild test-without-building "${common[@]}" -only-testing:BabyTabsUITests/E2ETodayTests $(result e2e-today) "$@" || status=$?
sleep 60
# shellcheck disable=SC2046
xcodebuild test-without-building "${common[@]}" -only-testing:BabyTabsUITests/E2ESleepTests $(result e2e-sleep) "$@" || status=$?
sleep 60
# shellcheck disable=SC2046
xcodebuild test-without-building "${common[@]}" -only-testing:BabyTabsUITests/E2ELogTests $(result e2e-log) "$@" || status=$?
sleep 60
# shellcheck disable=SC2046
xcodebuild test-without-building "${common[@]}" -only-testing:BabyTabsUITests/E2ERateLimitTests $(result e2e-rate-limit) "$@" || status=$?
exit "$status"
