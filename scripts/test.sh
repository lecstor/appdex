#!/usr/bin/env bash
# Runs the unit tests. With only the Command Line Tools installed, SwiftPM's
# default build system fails and the Testing framework is not on the default
# search path, so both are set explicitly here.
set -euo pipefail
cd "$(dirname "$0")/.."

FW="$(xcode-select -p)/Library/Developer/Frameworks"
swift test --build-system native \
  -Xswiftc -F -Xswiftc "$FW" \
  -Xlinker -F -Xlinker "$FW" \
  -Xlinker -rpath -Xlinker "$FW" \
  "$@"
