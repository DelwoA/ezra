#!/bin/bash
# Asks for the colours in Design and in the keyboard's theme on a background thread, as SwiftUI does while it draws an
# animation. A colour that needs the main thread ends the app there, and the compiler does not warn. The Simulator
# rarely shows it.
# Builds a small Mac Catalyst program, with the same default isolation as the app, and runs it.
# Usage: scripts/check-colors.sh <build folder>
set -euo pipefail
cd "$(dirname "$0")/.."

output=$1
mkdir -p "$output"

# A colour that is made anywhere else would escape the check below.
maker=Design/PaletteColors.swift
# Not the brace after `-> UIColor`, `extension UIColor` or the type of a computed property.
closure='dynamicProvider:|(^|return|[=(,[?{]) *UIColor *\{|UIColor *\{ *(\[[^]]*\] *)?[A-Za-z_]+ in|UIColor( *= *)?\.init *\{'
found=$(grep -rnE "$closure" --include='*.swift' App Design Keyboard Widgets |
    grep -v "^$maker:" || true)
[ -z "$found" ] || { echo "error: only $maker may make a colour that follows light and dark mode" >&2; echo "$found" >&2; exit 1; }

# Every colour in the theme, whatever its name, so that a new one is checked too.
theme=Keyboard/EzraKeyboard/Theme.swift
colors=$(sed -nE 's/^    static let ([A-Za-z]+) = UIColor\(.*/    Theme.\1,/p; s/^    static let ([A-Za-z]+) = Fill\(.*/    Theme.\1.top, Theme.\1.bottom,/p' "$theme")
[ -n "$colors" ] || { echo "error: no colours found in $theme; update this check" >&2; exit 1; }
printf 'import UIKit\n\nlet themeColors: [UIColor] = [\n%s\n]\n' "$colors" >"$output/ThemeColors.swift"

sdk=$(xcrun --sdk macosx --show-sdk-path)
xcrun swiftc -parse-as-library -swift-version 6 -default-isolation MainActor -warnings-as-errors \
    -sdk "$sdk" -target arm64-apple-ios18.0-macabi -Fsystem "$sdk/System/iOSSupport/System/Library/Frameworks" \
    -o "$output/check-colors" Design/*.swift "$theme" Keyboard/EzraKeyboard/Motion.swift "$output/ThemeColors.swift" \
    scripts/check-colors.swift
"$output/check-colors" || {
    echo "error: a colour crashes off the main thread, or ignores light and dark mode" >&2
    exit 1
}
