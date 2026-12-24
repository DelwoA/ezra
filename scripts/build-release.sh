#!/bin/bash
# Builds the app in Release, without signing.
# Usage: scripts/build-release.sh <simulator|device> <derived data folder> [SETTING=value ...]
# Prints the path of the built app. Fails on warnings as well as errors.
# Collects the texts of the packages too, which scripts/update-strings.sh needs; packages do not by default.
# Skips the dSYM: no check needs it, and making one can print warnings about missing cache files.
# A Simulator build has no llama.cpp. See Packages/EzraLlama/Package.swift.
set -euo pipefail
cd "$(dirname "$0")/.."

case $1 in
    simulator)
        export FOR_SIMULATOR=1
        destination='generic/platform=iOS Simulator'
        products=Release-iphonesimulator
        ;;
    device)
        unset FOR_SIMULATOR
        destination='generic/platform=iOS'
        products=Release-iphoneos
        ;;
    *)
        echo "error: build for simulator or device, not \"$1\"" >&2
        exit 1
        ;;
esac
derived_data=$2
shift 2
log="$derived_data/build.log"
mkdir -p "$derived_data"

if ! xcodebuild build \
    -project Ezra.xcodeproj -scheme EzraApp -configuration Release \
    -destination "$destination" \
    -derivedDataPath "$derived_data" -jobs "${JOBS:-4}" \
    ARCHS=arm64 CODE_SIGNING_ALLOWED=NO DEBUG_INFORMATION_FORMAT=dwarf SWIFT_EMIT_LOC_STRINGS=YES "$@" >"$log" 2>&1; then
    grep -E '(error|warning):|BUILD FAILED' "$log" >&2 || tail -40 "$log" >&2
    exit 1
fi
# Xcode prints one harmless notice for every target that has no App Intents.
if grep -E '(^|[^a-z])warning:' "$log" | grep -v 'Metadata extraction skipped, no AppIntents' >&2; then
    echo "error: the build has warnings (see above)" >&2
    exit 1
fi
echo "$derived_data/Build/Products/$products/EzraApp.app"
