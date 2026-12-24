#!/bin/bash
# Checks that the app and each extension are for iPhone only. A build that also claims iPad would need a layout
# for it, and App Store Connect would expect every orientation. What a framework inside the app says does not matter:
# llama.framework is for both.
# Usage: scripts/check-iphone-only.sh <path to EzraApp.app>
set -euo pipefail

app=$1
failed=0
for bundle in "$app" "$app"/PlugIns/*.appex; do
    family=$(plutil -extract UIDeviceFamily json -o - "$bundle/Info.plist")
    [ "$family" = '[1]' ] || { echo "error: $(basename "$bundle") is for device families $family, not [1]" >&2; failed=1; }
done
[ "$failed" = 0 ] || exit 1
echo "iPhone only: ok"
