#!/bin/bash
# Checks what the built Live Activity extension contains and links. It may only draw.
# Usage: scripts/check-live-activity-binary.sh <path to EzraApp.app>
# Needs a Release build for a device, like check-keyboard-binary.sh.
set -euo pipefail

app=$1
extension="$app/PlugIns/EzraLiveActivity.appex"
binary="$extension/EzraLiveActivity"
failed=0
report() {
    echo "error: $1" >&2
    [ -z "${2:-}" ] || echo "$2" | sed 's/^/    /' >&2
    failed=1
}

[ -f "$binary" ] || { echo "error: no Live Activity at $binary" >&2; exit 1; }

found=$(otool -L "$binary" | tail -n +2 |
    grep -E '/(CoreML|AVFAudio|AVFoundation|Speech|WebKit|Network|CFNetwork)\.framework/|@rpath|@executable_path|@loader_path' || true)
[ -z "$found" ] || report "the Live Activity links something it must not use" "$found"

# Demangled, because mangled names shorten words that repeat, such as "Activity".
symbols=$(nm "$binary" 2>/dev/null | xcrun swift-demangle || true)
# Without this, a stripped binary would pass the check below.
grep -q 'SessionLiveActivity' <<<"$symbols" ||
    report "no SessionLiveActivity symbols; the binary is stripped or is not the Live Activity"
for module in WhisperKit ArgmaxCore EzraInference EzraAudio EzraIPC EzraFormatting EzraLlama llama_ ggml_; do
    found=$(grep -m 3 "$module" <<<"$symbols" || true)
    [ -z "$found" ] || report "the Live Activity contains code from $module" "$found"
done

# Without these, iOS shows no Live Activity and stops the microphone when the app leaves the screen.
[ "$(plutil -extract NSSupportsLiveActivities raw "$app/Info.plist" 2>/dev/null)" = true ] ||
    report "the app does not declare Live Activities"
[ "$(plutil -extract UIBackgroundModes json -o - "$app/Info.plist" 2>/dev/null)" = '["audio"]' ] ||
    report "the app must declare the audio background mode, and no other"

[ "$failed" = 0 ] || exit 1
echo "Live Activity binary: ok ($(du -k "$binary" | cut -f 1) KB)"
