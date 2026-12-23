#!/bin/bash
# Checks which libraries a device build of the app carries: llama.cpp, and nothing else.
# Usage: scripts/check-frameworks.sh <path to EzraApp.app>
# Needs a device build: the framework has no code for the Simulator.
set -euo pipefail

app=$1
failed=0
report() { echo "error: $1" >&2; failed=1; }

found=$(cd "$app" && find . \( -name '*.framework' -o -name '*.dylib' \) | sort)
[ "$found" = ./Frameworks/llama.framework ] ||
    report "the app must contain exactly Frameworks/llama.framework, and contains: ${found:-nothing}"
otool -L "$app/EzraApp" | grep -q '@rpath/llama.framework/llama' || report "the app does not link llama.framework"

[ "$failed" = 0 ] || exit 1
echo "Frameworks: ok (llama.framework, $(du -k "$app/Frameworks/llama.framework/llama" | cut -f 1) KB)"
