#!/bin/bash
# Checks the privacy manifest of the app and of each extension in a build:
# it exists, promises no tracking and no data collection, and names every kind of required-reason API the code uses.
# The app's manifest also covers the frameworks in the app, because llama.framework comes without one.
# Usage: scripts/check-privacy.sh <path to EzraApp.app>
# Apple's list: https://developer.apple.com/documentation/bundleresources/describing-use-of-required-reason-api
set -euo pipefail

app=$1
failed=0
report() { echo "error: $1" >&2; failed=1; }

# Names that a binary contains when it uses an API of that kind.
categories='UserDefaults _OBJC_CLASS_\$_NSUserDefaults$
ActiveKeyboards ^activeInputModes$
FileTimestamp _(fstat|stat|lstat|fstatat|getattrlist|fgetattrlist)$|_NSFile(Creation|Modification)Date$|_NSURL(Creation|ContentModification)DateKey$|^attributesOfItemAtPath:
DiskSpace _(statfs|fstatfs|statvfs|fstatvfs)$|_NSFileSystem(Free)?Size$|_NSURLVolume(Available|Total)Capacity
SystemBootTime _mach_absolute_time$|^systemUptime$'

for bundle in "$app" "$app"/PlugIns/*.appex; do
    name=$(basename "$bundle" | sed 's/\.[a-z]*$//')
    manifest="$bundle/PrivacyInfo.xcprivacy"
    [ -f "$manifest" ] || { report "$name has no PrivacyInfo.xcprivacy"; continue; }
    [ "$(plutil -extract NSPrivacyTracking raw "$manifest")" = false ] || report "$name declares tracking"
    for key in NSPrivacyTrackingDomains NSPrivacyCollectedDataTypes; do
        [ "$(plutil -extract "$key" json -o - "$manifest")" = '[]' ] || report "$name: $key is not empty"
    done

    declared=$(plutil -extract NSPrivacyAccessedAPITypes json -o - "$manifest")
    # Undefined symbols are the system functions; selectors are plain strings in the binary.
    used=$(for binary in "$bundle/$name" "$bundle"/Frameworks/*.framework; do
        [ -d "$binary" ] && binary="$binary/$(basename "$binary" .framework)"
        [ ! -f "$binary" ] || { nm -u "$binary"; strings - "$binary"; }
    done)
    while read -r category pattern; do
        isUsed=$(grep -cE "$pattern" <<<"$used" || true)
        isDeclared=$(grep -c "NSPrivacyAccessedAPICategory$category" <<<"$declared" || true)
        [ "$isUsed" = 0 ] || [ "$isDeclared" != 0 ] || report "$name uses $category without declaring it"
        [ "$isUsed" != 0 ] || [ "$isDeclared" = 0 ] || report "$name declares $category without using it"
    done <<<"$categories"
done

[ "$failed" = 0 ] || exit 1
echo "Privacy manifests: ok"
