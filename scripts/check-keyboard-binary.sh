#!/bin/bash
# Checks what the built keyboard contains and links.
# Usage: scripts/check-keyboard-binary.sh <path to EzraApp.app>
# Needs a Release build, because Debug builds move the code into a separate library.
set -euo pipefail

app=$1
keyboard="$app/PlugIns/EzraKeyboard.appex"
binary="$keyboard/EzraKeyboard"
failed=0
report() {
    echo "error: $1" >&2
    [ -z "${2:-}" ] || echo "$2" | sed 's/^/    /' >&2
    failed=1
}

[ -f "$binary" ] || { echo "error: no keyboard at $binary" >&2; exit 1; }

# Frameworks are linked dynamically and show in `otool`. check-boundaries.sh keeps WebKit in the one file that records,
# and AVFAudio in the hidden keyboard test.
frameworks=$(otool -L "$binary" | tail -n +2)
found=$(echo "$frameworks" |
    grep -E '/(Speech|SwiftUI|SwiftUICore|Network|CFNetwork)\.framework/' || true)
[ -z "$found" ] || report "the keyboard links a framework it must not use" "$found"
found=$(echo "$frameworks" | grep -E '@rpath|@executable_path|@loader_path' || true)
[ -z "$found" ] || report "the keyboard links a bundled library" "$found"
found=$(find "$keyboard" \( -name '*.dylib' -o -name '*.framework' -o -name '*.mlmodelc' \) -print)
[ -z "$found" ] || report "the keyboard contains a library or model" "$found"

# Without its lists the keyboard shows no words and finds no emoji, and says nothing about it.
for list in words.txt next-words.txt emoji-en.txt emoji-names-en.txt; do
    [ -s "$keyboard/$list" ] || report "the keyboard does not contain $list"
done
# Without this one it cannot turn into text what the speech model returns.
[ -s "$keyboard/EzraWhisper_EzraWhisper.bundle/english.words" ] || report "the keyboard does not contain english.words"

# Swift packages are linked statically and show only as symbols.
symbols=$(nm "$binary" 2>/dev/null || true)
# Without this, a stripped binary would pass every check below.
grep -q 'EzraIPC' <<<"$symbols" || report "no EzraIPC symbols; the binary is stripped or is not the keyboard"
for module in WhisperKit ArgmaxCore EzraInference EzraMemory; do
    found=$(grep -m 3 "$module" <<<"$symbols" || true)
    [ -z "$found" ] || report "the keyboard contains code from $module" "$found"
done

[ "$failed" = 0 ] || exit 1
echo "Keyboard binary: ok ($(du -k "$binary" | cut -f 1) KB)"
