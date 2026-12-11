#!/bin/bash
# Picks the simulator CI tests on and prints its UDID (stdout); everything else goes to stderr.
# Not hardcoded, so a runner image that ships a newer Xcode or runtime keeps CI running:
# - runtime: the newest available iOS runtime the selected Xcode's simulator SDK can run (one newer
#   than the SDK can't run the build), or exactly IOS_SIMULATOR_RUNTIME (identifier or version);
# - device: IOS_SIMULATOR_DEVICE, else iPhone 17, which the R5 layout guard is calibrated on
#   (TodayLayoutUITests). Without iPhone 17, the first available iPhone, with a warning.
# An override that matches nothing fails rather than silently running somewhere else.
# Local run: ios/scripts/ci-resolve-simulator.sh
set -euo pipefail

sdk=$(xcrun --sdk iphonesimulator --show-sdk-version)
runtimes=$(xcrun simctl list runtimes available --json)
devices=$(xcrun simctl list devices available --json)
want_runtime=${IOS_SIMULATOR_RUNTIME:-}
want_device=${IOS_SIMULATOR_DEVICE:-}

# Newest first. Several runtimes can share a version (e.g. iOS-27-2 and the device-specific
# iOS-27-2-iPhone19-4), so the device is looked up across all runtimes of the newest version; the
# general runtime (shorter identifier) comes first, so the iPhone fallback never lands on a
# device-specific one while the general runtime has an iPhone.
candidates=$(jq -c --arg sdk "$sdk" --arg want "$want_runtime" '
  # Padded to three parts, so 27.2 and 27.2.0 tie and 27.2.1 sorts above 27.2.
  def v: split(".") | map(tonumber) | [.[0] // 0, .[1] // 0, .[2] // 0];
  [.runtimes[]
    | select(.platform == "iOS" and .isAvailable and (.version | v) <= ($sdk | v))
    | select($want == "" or .identifier == $want or .version == $want)]
  | sort_by((.version | v | map(-.)), (.identifier | length))' <<< "$runtimes")

if [ "$candidates" = "[]" ]; then
  available=$(jq -r '[.runtimes[] | select(.platform == "iOS") | "\(.identifier) (\(.version))"]
    | join(", ")' <<< "$runtimes")
  if [ -n "$want_runtime" ]; then
    echo "::error::IOS_SIMULATOR_RUNTIME=$want_runtime matches no available iOS runtime the iOS $sdk SDK can run. Available: ${available:-none}" >&2
  else
    echo "::error::No available iOS simulator runtime the iOS $sdk SDK can run. Available: ${available:-none}" >&2
  fi
  exit 1
fi

newest=$(jq -c '.[0].version as $v | map(select(.version == $v) | .identifier)' <<< "$candidates")

# Tab-separated runtime, name, UDID of the first available device named $1, or of the first
# available iPhone when $1 is empty.
find_device() {
  jq -r --argjson ids "$newest" --arg name "$1" '
    [$ids[] as $id | (.devices[$id] // [])[]
      | select(.isAvailable and (if $name == "" then .name | startswith("iPhone ") else .name == $name end))
      | "\($id)\t\(.name)\t\(.udid)"] | .[0] // empty' <<< "$devices"
}

device=${want_device:-iPhone 17}
found=$(find_device "$device")
if [ -z "$found" ]; then
  names=$(jq -r --argjson ids "$newest" \
    '[$ids[] as $id | (.devices[$id] // [])[] | .name] | unique | join(", ")' <<< "$devices")
  if [ -n "$want_device" ]; then
    echo "::error::IOS_SIMULATOR_DEVICE=$want_device is not an available simulator on $(jq -r 'join(", ")' <<< "$newest"). Available: ${names:-none}" >&2
    exit 1
  fi
  found=$(find_device "")
  if [ -z "$found" ]; then
    echo "::error::No available iPhone simulator on $(jq -r 'join(", ")' <<< "$newest"). Available: ${names:-none}" >&2
    exit 1
  fi
fi

IFS=$'\t' read -r runtime name udid <<< "$found"
if [ "$name" != "$device" ]; then
  echo "::warning::No $device simulator; using $name. The R5 layout guard is calibrated on iPhone 17." >&2
fi
echo "Simulator: $runtime, $name, $udid (iOS SDK $sdk)" >&2
echo "$udid"
