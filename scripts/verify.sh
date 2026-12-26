#!/bin/bash
# Runs every check. Run it before handing work back; CI runs the same script.
# JOBS sets the compile jobs for each of the two lanes (default 4).
set -euo pipefail
cd "$(dirname "$0")/.."

export JOBS=${JOBS:-4}
logs=build/verify-logs
mkdir -p "$logs"

test_package() {
    swift test --package-path "Packages/$1" --jobs "$JOBS" --disable-xctest "${@:2}"
}

# The build steps share one lane and the package tests the other, so at most two compilers run at once.
build_lane() {
    local app
    scripts/build-release.sh simulator build/release
    scripts/update-strings.sh --check
    # Builds for a device. The checks below look at that app, because it is the one that ships.
    scripts/check-identity.sh build/identity
    app=build/identity/Build/Products/Release-iphoneos/EzraApp.app
    scripts/check-frameworks.sh "$app"
    scripts/check-keyboard-binary.sh "$app"
    scripts/check-live-activity-binary.sh "$app"
    scripts/check-privacy.sh "$app"
    scripts/check-iphone-only.sh "$app"
}
test_lane() {
    test_package EzraKit -Xswiftc -warnings-as-errors
    test_package EzraWhisper -Xswiftc -warnings-as-errors
    test_package EzraWhisperKit
}

echo "==> Format"
swift format lint --strict --recursive App Design Keyboard Widgets UITests scripts Packages/*/Package.swift Packages/*/Sources Packages/*/Tests
echo "==> Boundaries"
scripts/check-boundaries.sh
echo "==> Promises about recordings"
scripts/check-promises.sh
echo "==> Colours"
scripts/check-colors.sh build/colors
echo "==> Look-up after a merge"
scripts/already-passed.test.sh
echo "==> Project"
xcodegen generate --quiet

echo "==> Package tests, Release build, binary and identity (in parallel)"
# `set -e` does not work inside a function that is part of a condition, so each lane is its own process.
(test_lane) >"$logs/tests.log" 2>&1 &
tests=$!
(build_lane) >"$logs/build.log" 2>&1 &
build=$!

failed=0
wait "$tests" || { failed=1; echo "error: package tests failed" >&2; cat "$logs/tests.log" >&2; }
wait "$build" || { failed=1; echo "error: build checks failed" >&2; cat "$logs/build.log" >&2; }
[ "$failed" = 0 ] || exit 1

grep -E 'Test run with' "$logs/tests.log"
cat "$logs/build.log"
echo "All checks passed"
