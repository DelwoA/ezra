#!/bin/bash
# Builds the app for the Simulator in Release, without signing.
# Usage: scripts/build-simulator.sh <derived data folder> [SETTING=value ...]
# Prints the path of the built app. Fails on warnings as well as errors.
# Skips the dSYM: no check needs it, and making one can print warnings about missing cache files.
set -euo pipefail
cd "$(dirname "$0")/.."

derived_data=$1
shift
log="$derived_data/build.log"
mkdir -p "$derived_data"

if ! xcodebuild build \
    -project Ezra.xcodeproj -scheme EzraApp -configuration Release \
    -destination 'generic/platform=iOS Simulator' \
    -derivedDataPath "$derived_data" -jobs "${JOBS:-4}" \
    ARCHS=arm64 CODE_SIGNING_ALLOWED=NO DEBUG_INFORMATION_FORMAT=dwarf "$@" >"$log" 2>&1; then
    grep -E '(error|warning):|BUILD FAILED' "$log" >&2 || tail -40 "$log" >&2
    exit 1
fi
# Xcode prints one harmless notice for every target that has no App Intents.
if grep -E '(^|[^a-z])warning:' "$log" | grep -v 'Metadata extraction skipped, no AppIntents' >&2; then
    echo "error: the build has warnings (see above)" >&2
    exit 1
fi
echo "$derived_data/Build/Products/Release-iphonesimulator/EzraApp.app"
