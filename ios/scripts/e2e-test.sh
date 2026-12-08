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
#                         e2e-log.xcresult, e2e-breastfeed.xcresult, e2e-edit.xcresult,
#                         e2e-charts.xcresult, e2e-quick-actions.xcresult, e2e-settings-*.xcresult, e2e-development.xcresult
#                         and e2e-rate-limit.xcresult
#                         (default: a new temp directory per run, kept after the run). A given
#                         directory is created if missing; each run replaces only its own
#                         bundles there and leaves everything else alone.
#
# The script prints "E2E results: <absolute dir>" before the tests and again on exit, followed by
# the bundles that exist, also when a step fails.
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

if [[ -z "${RESULTS_DIR:-}" ]]; then
  results_dir=$(mktemp -d "${TMPDIR:-/tmp}/babytabs-e2e.XXXXXX")
elif [[ -e "$RESULTS_DIR" && ! -d "$RESULTS_DIR" ]]; then
  echo "RESULTS_DIR $RESULTS_DIR exists and is not a directory." >&2
  exit 1
else
  mkdir -p "$RESULTS_DIR"
fi
results_dir=$(cd "${results_dir:-$RESULTS_DIR}" && pwd)
bundles=(e2e e2e-today e2e-sleep e2e-log e2e-breastfeed e2e-edit e2e-charts e2e-quick-actions
  e2e-settings-account e2e-settings-household e2e-settings-tracking e2e-settings-babies e2e-development
  e2e-reachability e2e-rate-limit)

print_results() {
  echo "E2E results: $results_dir"
  for name in "${bundles[@]}"; do
    if [[ -e "$results_dir/$name.xcresult" ]]; then echo "  $results_dir/$name.xcresult"; fi
  done
}

log_dir=$(mktemp -d)
log="$log_dir/backend.log"
docker compose -f "$repo/docker-compose.yml" logs -f --no-log-prefix backend >"$log" 2>&1 &
logs_pid=$!
trap 'kill "$logs_pid" 2>/dev/null || true; rm -rf "$log_dir"; print_results' EXIT
print_results

common=(-project "$repo/ios/BabyTabs.xcodeproj" -scheme BabyTabs -destination "$destination" -parallel-testing-enabled NO)
# xcodebuild refuses an existing -resultBundlePath: clear this step's own bundle, nothing else.
run_suite() {
  local suite=$1 name=$2
  rm -rf "${results_dir:?}/$name.xcresult"
  xcodebuild test-without-building "${common[@]}" -only-testing:"BabyTabsUITests/$suite" \
    -resultBundlePath "$results_dir/$name.xcresult" "${@:3}"
}

xcodebuild build-for-testing "${common[@]}" "$@"

export TEST_RUNNER_BABYTABS_E2E_API_URL="$api" TEST_RUNNER_BABYTABS_E2E_LOG="$log"
status=0
run_suite E2ETests e2e "$@" || status=$?
sleep 60
run_suite E2ETodayTests e2e-today "$@" || status=$?
sleep 60
run_suite E2ESleepTests e2e-sleep "$@" || status=$?
sleep 60
run_suite E2ELogTests e2e-log "$@" || status=$?
sleep 60
run_suite E2EBreastfeedTests e2e-breastfeed "$@" || status=$?
sleep 60
run_suite E2EEditTests e2e-edit "$@" || status=$?
sleep 60
run_suite E2EChartsTests e2e-charts "$@" || status=$?
sleep 60
run_suite E2EQuickActionTests e2e-quick-actions "$@" || status=$?
# One Settings test a minute: each signs in two or three times.
for test in account:testHomeAndAccount household:testHouseholdMembersInviteAndDelete \
  tracking:testTrackingFollowsToToday babies:testBabiesAddEditRemove; do
  sleep 60
  run_suite "E2ESettingsTests/${test#*:}" "e2e-settings-${test%%:*}" "$@" || status=$?
done
sleep 60
run_suite E2EDevelopmentTests e2e-development "$@" || status=$?
sleep 60
run_suite E2EReachabilityTests e2e-reachability "$@" || status=$?
sleep 60
run_suite E2ERateLimitTests e2e-rate-limit "$@" || status=$?
exit "$status"
