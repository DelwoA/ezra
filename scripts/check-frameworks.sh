#!/bin/bash
# Checks that the app carries no library of its own: everything in it is linked statically.
# Usage: scripts/check-frameworks.sh <path to EzraApp.app>
# Needs a Release build, because Debug builds move the code into a separate library.
set -euo pipefail

app=$1
failed=0
report() { echo "error: $1" >&2; failed=1; }

[ -f "$app/EzraApp" ] || { echo "error: no app at $app" >&2; exit 1; }
found=$(cd "$app" && find . \( -name '*.framework' -o -name '*.dylib' \) | sort)
[ -z "$found" ] || report "the app must contain no framework or library, and contains: $found"
found=$(otool -L "$app/EzraApp" | grep -E '@rpath|@executable_path|@loader_path' || true)
[ -z "$found" ] || report "the app links a bundled library: $found"

[ "$failed" = 0 ] || exit 1
echo "Frameworks: ok (none)"
