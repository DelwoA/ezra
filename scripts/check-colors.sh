#!/bin/bash
# Asks for the colours in Design on a background thread, as SwiftUI does while it draws an animation. A colour that
# needs the main thread ends the app there, and the compiler does not warn. The Simulator rarely shows it.
# Builds a small Mac Catalyst program, with the same default isolation as the app, and runs it.
# Usage: scripts/check-colors.sh <build folder>
set -euo pipefail
cd "$(dirname "$0")/.."

output=$1
mkdir -p "$output"
sdk=$(xcrun --sdk macosx --show-sdk-path)
xcrun swiftc -parse-as-library -swift-version 6 -default-isolation MainActor -warnings-as-errors \
    -sdk "$sdk" -target arm64-apple-ios18.0-macabi -Fsystem "$sdk/System/iOSSupport/System/Library/Frameworks" \
    -o "$output/check-colors" Design/*.swift scripts/check-colors.swift
"$output/check-colors" || {
    echo "error: a colour in Design crashes off the main thread, or ignores light and dark mode" >&2
    exit 1
}
