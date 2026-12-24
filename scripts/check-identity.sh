#!/bin/bash
# Checks that Config/AppIdentity.xcconfig is the only place that holds the app's identity:
# 1. no other file repeats its values;
# 2. a build with another identity contains the new values and none of the old ones. It is a device build, so that
#    the checks of what the app carries can use it too.
# Usage: scripts/check-identity.sh [derived data folder]. Needs a generated project.
set -euo pipefail
cd "$(dirname "$0")/.."

config=Config/AppIdentity.xcconfig
derived_data=${1:-build/identity}
failed=0
report() {
    echo "error: $1" >&2
    [ -z "${2:-}" ] || echo "$2" | sed 's/^/    /' >&2
    failed=1
}

setting() {
    local value
    value=$(sed -nE "s/^$1 = (.+)$/\1/p" "$config")
    [ -n "$value" ] || { echo "error: $1 is missing from $config" >&2; exit 1; }
    echo "$value"
}
bundle_id_base=$(setting APP_BUNDLE_ID_BASE)
url_scheme=$(setting APP_URL_SCHEME)
display_name=$(setting APP_DISPLAY_NAME)
keyboard_name=$(setting KEYBOARD_DISPLAY_NAME)

# --- 1. Source files. Documentation may name the app.
files=$(git ls-files -co --exclude-standard | grep -vE "\.md$|^LICENSE$|^$config$")
search() { tr '\n' '\0' <<<"$files" | xargs -0 grep -nHI "$@" 2>/dev/null || true; }
escape() { sed -E 's/[][(){}.*+?^$|\\/]/\\&/g' <<<"$1"; }

# The App Group contains the bundle ID base, so this finds it too.
found=$(search -iF "$bundle_id_base")
[ -z "$found" ] || report "the bundle ID or App Group is hard-coded" "$found"
found=$(search -iF "$url_scheme://")
[ -z "$found" ] || report "the URL scheme is hard-coded" "$found"
# As a whole word inside a Swift string or a property list value. "EzraIPC" is a module, not the name.
for name in "$display_name" "$keyboard_name" "$url_scheme"; do
    word="\\b$(escape "$name")\\b"
    found=$(search -E "\"[^\"]*$word[^\"]*\"" | grep -E '^[^:]+\.swift:' || true)
    [ -z "$found" ] || report "\"$name\" is hard-coded in a string" "$found"
    found=$(search -E "<string>[^<]*$word" | grep -E '^[^:]+\.(plist|entitlements|strings|xcprivacy):' || true)
    [ -z "$found" ] || report "\"$name\" is hard-coded in a property list" "$found"
done
[ "$failed" = 0 ] || exit 1

# --- 2. A build with another identity. The name has a space, because a new name may have one.
app=$(scripts/build-release.sh device "$derived_data" \
    APP_DISPLAY_NAME='Zed Voice' KEYBOARD_DISPLAY_NAME='Zed Keys' \
    APP_BUNDLE_ID_BASE=com.example.zed APP_URL_SCHEME=zedvoice)

expect() {
    local file=$1 key=$2 expected=$3 actual
    actual=$(plutil -extract "$key" raw "$file" 2>/dev/null || echo "nothing")
    [ "$actual" = "$expected" ] || report "$file: $key is \"$actual\", expected \"$expected\""
}
app_info="$app/Info.plist"
keyboard_info="$app/PlugIns/EzraKeyboard.appex/Info.plist"
activity_info="$app/PlugIns/EzraLiveActivity.appex/Info.plist"
expect "$app_info" CFBundleIdentifier com.example.zed
expect "$app_info" CFBundleDisplayName 'Zed Voice'
expect "$app_info" CFBundleURLTypes.0.CFBundleURLName com.example.zed
expect "$app_info" CFBundleURLTypes.0.CFBundleURLSchemes.0 zedvoice
expect "$keyboard_info" CFBundleIdentifier com.example.zed.keyboard
expect "$keyboard_info" CFBundleDisplayName 'Zed Keys'
expect "$activity_info" CFBundleIdentifier com.example.zed.liveactivity
expect "$activity_info" CFBundleDisplayName 'Zed Voice'
# It gets everything from ActivityKit, so it needs no access to the shared files.
expect "$activity_info" AppGroupID nothing
for info in "$app_info" "$keyboard_info"; do
    expect "$info" AppBundleIDBase com.example.zed
    expect "$info" AppGroupID group.com.example.zed
    expect "$info" AppURLScheme zedvoice
done
# An unsigned build does not contain entitlements, so check that the source files use the setting.
for file in App/EzraApp/EzraApp.entitlements Keyboard/EzraKeyboard/EzraKeyboard.entitlements; do
    actual=$(plutil -convert json -o - "$file")
    [ "$actual" = '{"com.apple.security.application-groups":["$(APP_GROUP_ID)"]}' ] ||
        report "$file must contain only the App Group setting" "$actual"
done
found=$(find Widgets -name '*.entitlements')
[ -z "$found" ] || report "the Live Activity must have no entitlements" "$found"
found=$(grep -rlF "$bundle_id_base" "$app" || true)
[ -z "$found" ] || report "the renamed build still contains $bundle_id_base" "$found"

[ "$failed" = 0 ] || exit 1
echo "Identity: ok"
