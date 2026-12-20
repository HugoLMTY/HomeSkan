#!/bin/sh
# Runs HomeSkanKit's tests in Swift's official Linux image (no Mac needed): tools/swift-test.sh [swift test args]
# Uses a build folder outside the package so parallel runs on copies do not collide.
set -e
here=$(cd "$(dirname "$0")/.." && pwd)
build=${SWIFT_BUILD_DIR:-/tmp/homeskankit-build}
mkdir -p "$build"
exec docker run --rm -v "$here/HomeSkanKit:/pkg" -v "$build:/build" -w /pkg swift:6.0-noble \
  swift test --scratch-path /build "$@"
