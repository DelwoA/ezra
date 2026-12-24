#!/bin/bash
# Copies every text the user sees from the last Release build into the Localizable.xcstrings files.
# Translations stay. Texts that no longer exist are removed, or marked stale if they have a translation.
# Usage: scripts/update-strings.sh [--check]
# --check changes nothing and fails if a file is out of date. Needs scripts/build-release.sh simulator build/release.
set -euo pipefail
cd "$(dirname "$0")/.."

check=${1:-}
objects=build/release/Build/Intermediates.noindex/Ezra.build/Release-iphonesimulator
# The way through Settings is written in a package, and its texts are looked up in the app.
setup_objects=build/release/Build/Intermediates.noindex/EzraKit.build/Release-iphonesimulator/EzraSetup-t.build
setup_sources=Packages/EzraKit/Sources/EzraSetup
temporary=$(mktemp -d)
trap 'rm -rf "$temporary"' EXIT
failed=0

for folder in App/EzraApp Keyboard/EzraKeyboard Widgets/EzraLiveActivity; do
    target=$(basename "$folder")
    catalog="$folder/Localizable.xcstrings"
    built=("$objects/$target.build")
    sources=("$folder" Widgets/Shared)
    if [ "$target" = EzraApp ]; then
        built+=("$setup_objects")
        sources+=("$setup_sources")
    fi
    found=()
    while IFS= read -r file; do
        # Xcode leaves the output of deleted source files behind.
        [ -z "$(find "${sources[@]}" -name "$(basename "$file" .stringsdata).swift")" ] || found+=("$file")
    done < <(find "${built[@]}" -name '*.stringsdata')
    [ "${#found[@]}" -gt 0 ] || { echo "error: no built texts for $target; build first" >&2; exit 1; }

    cp "$catalog" "$temporary/Localizable.xcstrings"
    xcrun xcstringstool sync "$temporary/Localizable.xcstrings" --stringsdata "${found[@]}"
    if [ "$check" != --check ]; then
        cp "$temporary/Localizable.xcstrings" "$catalog"
    elif ! cmp -s "$temporary/Localizable.xcstrings" "$catalog"; then
        echo "error: $catalog is out of date; run scripts/update-strings.sh" >&2
        diff "$catalog" "$temporary/Localizable.xcstrings" | head -20 >&2 || true
        failed=1
    fi
done
[ "$failed" = 0 ] || exit 1
echo "Strings: ok"
