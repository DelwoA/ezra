#!/bin/bash
# Runs the UI tests of the keyboard and the app on a new Simulator, and deletes that Simulator afterwards.
# The Simulator needs several gigabytes of memory. Do not run this on a Mac that is in use: the ui-tests workflow
# runs it on GitHub (gh workflow run ui-tests.yml --ref <branch>).
# Usage: scripts/ui-tests.sh [TestClass/testMethod ...]
#   DEVICE: device type (default "iPhone SE (3rd generation)", which shows our own globe key)
#   JOBS:   compile jobs (default 4)
# Screenshots and details are in build/ui-tests/results.xcresult.
set -euo pipefail
cd "$(dirname "$0")/.."

device=${DEVICE:-iPhone 12 Pro Max}
output=build/ui-tests
results=$output/results.xcresult
mkdir -p "$output"
rm -rf "$results"

only=()
for test in "$@"; do only+=("-only-testing:EzraUITests/$test"); done

xcodegen generate --quiet
# llama.cpp has no code for the Simulator. See Packages/EzraLlama/Package.swift.
export FOR_SIMULATOR=1
simulator=$(xcrun simctl create "UI tests $$" "$device")
trap 'xcrun simctl shutdown "$simulator" 2>/dev/null || true; xcrun simctl delete "$simulator"' EXIT
xcrun simctl boot "$simulator" &
boot=$!

# Signed to run locally: without a signature there is no App Group, and nothing to test.
if ! xcodebuild build-for-testing -project Ezra.xcodeproj -scheme EzraApp -configuration Debug \
    -destination "id=$simulator" -derivedDataPath "$output/derived" -jobs "${JOBS:-4}" \
    >"$output/build.log" 2>&1; then
    grep -E '(error|warning):' "$output/build.log" >&2 || tail -40 "$output/build.log" >&2
    exit 1
fi
wait "$boot"
xcrun simctl bootstatus "$simulator" >/dev/null
case "$*" in *Dark*) xcrun simctl ui "$simulator" appearance dark ;; esac
# iOS lists the keyboard in Settings only once the app is installed.
xcrun simctl install "$simulator" "$output/derived/Build/Products/Debug-iphonesimulator/EzraApp.app"

xcrun simctl io "$simulator" recordVideo --codec h264 --force "$output/video.mp4" >/dev/null 2>&1 &
film=$!
# Collecting diagnostics after a failure takes minutes and shows nothing that the result does not.
status=0
xcodebuild test-without-building -project Ezra.xcodeproj -scheme EzraApp -configuration Debug \
    -destination "id=$simulator" -derivedDataPath "$output/derived" -resultBundlePath "$results" \
    -collect-test-diagnostics never ${only[@]+"${only[@]}"} >"$output/test.log" 2>&1 || status=$?
kill -INT $film 2>/dev/null || true; wait $film 2>/dev/null || true
grep -E "^Test Case .*(passed|failed)|: error: |Executed [0-9]+ tests" "$output/test.log" || tail -40 "$output/test.log"
# A name that matches no test must not count as a pass.
for test in ${1+"$@"}; do
    if ! grep -qE "^Test Case '-\[EzraUITests\.${test/\// }[] ].*(passed|failed)" "$output/test.log"; then
        echo "No test ran for $test. Check the name." >&2
        status=1
    fi
done
# Apple's sizes on other iPhones: narrow, middle and widest.
number=0
for other in "iPhone SE (3rd generation)" "iPhone 17" "iPhone 17 Pro Max"; do
    number=$((number + 1))
    next=$(xcrun simctl create "Sizes $number" "$other") || continue
    xcrun simctl bootstatus "$next" -b >/dev/null
    xcodebuild test-without-building -project Ezra.xcodeproj -scheme EzraApp -configuration Debug \
        -destination "id=$next" -derivedDataPath "$output/derived" -resultBundlePath "$output/other-$number.xcresult" \
        -collect-test-diagnostics never ${only[@]+"${only[@]}"} >"$output/other-$number.log" 2>&1 || true
    xcrun simctl shutdown "$next"; xcrun simctl delete "$next"
done
exit "$status"
