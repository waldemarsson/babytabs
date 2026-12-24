#!/bin/bash
# CI only: selects XCODE_VERSION. The image defaults to 27.1; the factory builds with XCODE_VERSION,
# so local and CI results agree. An image that no longer ships it keeps its default Xcode with a
# warning instead of failing; the simulator resolver then follows that Xcode's SDK.
set -euo pipefail

xcode="/Applications/Xcode_${XCODE_VERSION}.app"
if [ -d "$xcode" ]; then
  sudo xcode-select -s "$xcode"
else
  echo "::warning::Xcode $XCODE_VERSION not on this image; using $(xcode-select -p) ($(xcodebuild -version | head -1))"
fi
xcodebuild -version
