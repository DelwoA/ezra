#!/bin/bash
# Checks the source for code that crosses a package or process boundary.
# See section 9.1 of ARCHITECTURE_AND_PLAN.md.
set -euo pipefail
cd "$(dirname "$0")/.."

failed=0
report() {
    echo "error: $1" >&2
    [ -z "${2:-}" ] || echo "$2" | sed 's/^/    /' >&2
    failed=1
}

# Tracked and new Swift files under the given folders, without build output.
swift_files() { git ls-files -co --exclude-standard -- "$@" | grep '\.swift$' || true; }

# Prints "file:line:text" for matches of the regular expression in the files on standard input.
matches() { tr '\n' '\0' | xargs -0 grep -nHE "$1" 2>/dev/null || true; }

# Prints "file: module" for each import. Handles attributes, access levels and `import struct A.B`.
imports() {
    matches '^[[:space:]]*(@[A-Za-z_]+(\([^)]*\))?[[:space:]]+)*((public|package|internal|fileprivate|private)[[:space:]]+)?import[[:space:]]' |
        sed -E 's/^([^:]+):[0-9]+:.*import[[:space:]]+((struct|class|enum|protocol|typealias|func|let|var|actor)[[:space:]]+)?([A-Za-z_0-9]+).*/\1: \4/'
}

# Reports imports in a folder that are not on its list. Each further argument, "file: module", allows one more import in
# one file.
allow_imports() {
    local folder=$1 allowed=$2 exceptions=none found
    shift 2
    [ $# = 0 ] || exceptions=$(printf '%s\n' "$@")
    [ -n "$(swift_files "$folder")" ] || report "no Swift files in $folder; is the path right?"
    found=$(swift_files "$folder" | imports | grep -vxF "$exceptions" | grep -vE ": ($allowed)$" || true)
    [ -z "$found" ] || report "$folder may import only ${allowed//|/, }" "$found"
}

# Ways to write to a log.
logs='Logger|os_log|NSLog|[pP]rint *\(|dump\(|fputs'

# 1. EzraKit has no external dependencies.
found=$(grep -nE '\.package\(|\.binaryTarget\(|\.plugin\(' Packages/EzraKit/Package.swift || true)
[ -z "$found" ] || report "EzraKit must not depend on other packages" "$found"
# Neither has the engine for the keyboard. It reads a model and sound, and has no way to keep or tell what was said.
found=$(grep -nE '\.package\(|\.binaryTarget\(|\.plugin\(' Packages/EzraWhisper/Package.swift || true)
[ -z "$found" ] || report "EzraWhisper must not depend on other packages" "$found"
allow_imports Packages/EzraWhisper/Sources 'Accelerate|CoreML|Foundation'
found=$(swift_files Packages/EzraWhisper/Sources | matches "$logs|FileManager|FileHandle|\.write\(to:" || true)
[ -z "$found" ] || report "EzraWhisper must not log or store anything" "$found"

# 2. The keyboard, and the packages it links, use only what they need.
# The hidden keyboard test is the one place that may open the microphone.
tester=Keyboard/EzraKeyboard/MicrophoneTest.swift
[ -f "$tester" ] || report "$tester is gone; update this check"
# One file opens copied pictures. It asks how large one is before it decodes it, because a whole photo can cost more
# memory than a keyboard has.
thumbnail=Keyboard/EzraKeyboard/ClipboardThumbnail.swift
[ -f "$thumbnail" ] || report "$thumbnail is gone; update this check"
# One file runs the engine behind the keys' haptics.
taps=Keyboard/EzraKeyboard/KeyTaps.swift
[ -f "$taps" ] || report "$taps is gone; update this check"
# A dictation has three: the hidden page that records, the owner of the speech model, and the one that joins them.
page=Keyboard/EzraKeyboard/WebMicrophone.swift
speech=Keyboard/EzraKeyboard/SpeechModel.swift
dictation=Keyboard/EzraKeyboard/OwnDictation.swift
for file in "$page" "$speech" "$dictation"; do
    [ -f "$file" ] || report "$file is gone; update this check"
done
allow_imports Keyboard/EzraKeyboard 'UIKit|Foundation|Synchronization|os|EzraIPC|EzraFormatting' \
    "$tester: AVFAudio" "$thumbnail: ImageIO" "$taps: CoreHaptics" \
    "$page: WebKit" "$page: EzraAudio" "$speech: EzraAudio" "$speech: EzraDictation" "$speech: EzraWhisper" \
    "$dictation: EzraAudio" "$dictation: EzraDictation"
# The two that hear may measure sound or pass it on, but not keep it, and nothing they hear may reach a log.
found=$(printf '%s\n' "$tester" "$page" |
    matches "AVAudioFile|AVAudioRecorder|FileManager|FileHandle|UserDefaults|\.write\(|$logs")
[ -z "$found" ] || report "what opens the microphone must not store or log anything" "$found"
found=$(printf '%s\n' "$speech" "$dictation" | matches "$logs")
[ -z "$found" ] || report "a dictation must not reach a log" "$found"
# The page is a browser. This line in it forbids every address, and WebKit enforces it.
grep -qF "content=\"default-src 'none';" "$page" || report "$page must forbid its page every address"
found=$(matches 'load\(URLRequest|loadFileURL|loadSimulatedRequest|connect-src|\.default\(\)' <<<"$page")
[ -z "$found" ] || report "$page may show only its own text" "$found"
# The colours, which the keyboard also compiles.
allow_imports Design 'UIKit'
# The Live Activity only draws. Its Stop button runs in the app.
allow_imports Widgets 'ActivityKit|AppIntents|Foundation|SwiftUI|WidgetKit'
allow_imports Packages/EzraKit/Sources/EzraIPC 'Foundation|Dispatch|notify|os'
allow_imports Packages/EzraKit/Sources/EzraFormatting 'CoreGraphics|Foundation'
# One dictation, whoever runs the engine. It may not know the catalogue of models or the downloader.
allow_imports Packages/EzraKit/Sources/EzraDictation 'EzraAudio|EzraFormatting|EzraIPC|Foundation|Synchronization|os'
# What the introduction shows is decided here, so that it can be tested without a phone.
allow_imports Packages/EzraKit/Sources/EzraSetup 'Foundation'
# Joins the two packages of the keyboard for the app. The keyboard may not link it.
allow_imports Packages/EzraKit/Sources/EzraMemory 'EzraFormatting|EzraIPC|Foundation|Observation'

# 3. project.yml gives the keyboard no other package product, and the Live Activity none at all.
linked() {
    awk -v name="$1:" '/^  [A-Za-z]/ { target = $1 } target == name && /product:|target:|framework:|sdk:/ { print $NF }' \
        project.yml
}
grep -qx '  EzraLiveActivity:' project.yml || report "EzraLiveActivity is not in project.yml; update this check"
found=$(linked EzraLiveActivity)
[ -z "$found" ] || report "EzraLiveActivity may link no package or framework in project.yml" "$found"
found=$(linked EzraKeyboard | grep -vxE 'EzraIPC|EzraFormatting|EzraAudio|EzraDictation|EzraWhisper' || true)
[ -z "$found" ] || report "EzraKeyboard may link only what a dictation needs in project.yml" "$found"

# 4. Only EzraWhisperKit imports WhisperKit.
only_in() {
    local package=$1 modules=$2 found
    found=$(swift_files App Design Keyboard Widgets UITests Packages | grep -v "^Packages/$package/" | imports |
        grep -E ": ($modules)$" || true)
    [ -z "$found" ] || report "only $package may import ${modules//|/, }" "$found"
}
only_in EzraWhisperKit 'WhisperKit|ArgmaxCore|ArgmaxOSS'

# 5. Only the model downloader uses the network. Its tests run a server on this Mac.
downloader=Packages/EzraKit/Sources/EzraInference/ModelDownloader.swift
[ -f "$downloader" ] || report "$downloader is gone; update this check"
found=$(swift_files App Design Keyboard Widgets UITests Packages | grep -vxF "$downloader" |
    grep -vE '^Packages/EzraKit/Tests/EzraInferenceTests/(LocalServer|ModelDownloaderTests)\.swift$' |
    matches 'URLSession|NWConnection|NWListener|CFNetwork|import Network|https?://' |
    # The name of the system's "downloads finished" event, which the app passes on.
    grep -vE '^App/EzraApp/AppDelegate\.swift:[0-9]+:.* handleEventsForBackgroundURLSession identifier: String,$' |
    grep -vE '^Packages/EzraWhisperKit/Package\.swift:' || true)
[ -z "$found" ] || report "only $downloader may use the network" "$found"

# 6. No escape from the concurrency checks.
found=$(swift_files App Design Keyboard Widgets UITests Packages | grep -v '^Packages/EzraWhisperKit/' |
    matches '@unchecked Sendable|nonisolated\(unsafe\)|@preconcurrency' || true)
[ -z "$found" ] || report "concurrency checks may be relaxed only in EzraWhisperKit" "$found"

# 7. One place in the keyboard opens the app, and it needs a HandoffLink. The feature flag depends on this.
launcher=Keyboard/EzraKeyboard/HostLauncher.swift
[ -f "$launcher" ] || report "$launcher is gone; update this check"
found=$(swift_files Keyboard Design | grep -vxF "$launcher" |
    matches 'UIApplication|extensionContext|openURL|[^A-Za-z]URL\(string:|LSApplicationWorkspace|NSSelectorFromString' || true)
[ -z "$found" ] || report "only $launcher may open anything" "$found"

# 8. The glossary costs memory, so it is loaded for a dictation and nowhere else in the keyboard. The word itself may
# stand on a button.
found=$(swift_files Keyboard Design | grep -vxF "$dictation" | matches '(^|[^"])Glossary|TranscriptFormatter' || true)
[ -z "$found" ] || report "only $dictation may load the glossary in the keyboard" "$found"

# 9. What the Live Activity shows is stored by iOS and visible on the Lock Screen, so it holds no words.
found=$(swift_files Widgets/Shared | matches '(let|var)[[:space:]]+[A-Za-z_]+:[[:space:]]*\[?(String|Substring|AttributedString|Data)' || true)
[ -z "$found" ] || report "the Live Activity must not carry text" "$found"

# 10. iOS draws a light or dark grey around every keyboard, as the app in front wants it. A keyboard that chooses for
# itself is a dark slab in a light app, or the other way round.
found=$(swift_files Keyboard Design | matches 'overrideUserInterfaceStyle|traitOverrides' || true)
[ -z "$found" ] || report "the keyboard must follow the app in front in light and dark" "$found"

# 11. The clipboard history holds what the user copied. Only the keyboard reads it. The app can erase it, by name.
found=$(swift_files App Design Widgets | matches 'Clipboard(Store|Item|Client|Keeper|Card|Name)' || true)
[ -z "$found" ] || report "only the keyboard may read the clipboard history" "$found"
# Reading iOS's clipboard can make iOS ask the user, so one file does it, and only when `ClipboardClient` says so.
found=$(swift_files Keyboard Design | grep -vxF Keyboard/EzraKeyboard/Pasteboard.swift | matches 'UIPasteboard' || true)
[ -z "$found" ] || report "only Pasteboard.swift may use iOS's clipboard in the keyboard" "$found"
# The app never looks at a copy. It may put one there, and ask for the count, which makes iOS ask nobody.
found=$(swift_files App Widgets | matches 'UIPasteboard' |
    grep -vE 'UIPasteboard\.(changedNotification|general\.(changeCount|string = ))' || true)
[ -z "$found" ] || report "the app may not read iOS's clipboard" "$found"
# The words that were learned have two sides, and each writes only its own files.
found=$(swift_files App Design Widgets | matches 'KeyboardMemoryStore' || true)
[ -z "$found" ] || report "only the keyboard may write what was typed" "$found"
found=$(swift_files Keyboard Design | matches 'MemoryHost|DictationLearner' || true)
[ -z "$found" ] || report "only the app may erase what was learned" "$found"
# Nothing that was copied, typed or said may reach a log or the message of a crash.
private=$(swift_files App Keyboard Packages/EzraKit/Sources |
    grep -E '/(Clipboard[^/]*|Pasteboard|ProtectedDisk|Memory[^/]*|Typed[^/]*|LearnedWords|YourWords)\.swift$' || true)
for file in EzraIPC/ClipboardFiles EzraIPC/ProtectedDisk EzraIPC/MemoryFiles EzraFormatting/MemoryCounts \
    EzraFormatting/TypedText EzraFormatting/TypedMemory EzraFormatting/YourWords; do
    grep -qx "Packages/EzraKit/Sources/$file.swift" <<<"$private" ||
        report "$file.swift is gone; update this check"
done
found=$(matches "$logs|fatalError|precondition|assert(ionFailure)?\(" <<<"$private")
[ -z "$found" ] || report "the clipboard and the memory must not log anything or explain a crash" "$found"
# No test on a Mac can see that a file is encrypted while the iPhone is locked. The weaker options only have longer
# names, such as completeFileProtectionUnlessOpen, so the name has to end here. `disk` is ProtectedDisk. `store` is the
# keyboard's KeyboardMemoryStore and `host` the app's MemoryHost, and both write with it.
found=$(matches '\.write\(|createFile|FileHandle|OutputStream' <<<"$private" |
    grep -vE 'disk\.write\(|store\.write\((typed|spoken):|host\.write\(|\.write\(.*completeFileProtection([^A-Za-z]|$)' || true)
[ -z "$found" ] || report "the clipboard and the memory must write with complete file protection" "$found"

# 12. iOS hands over names and text replacements on a thread of its own. A closure from the keyboard's code belongs to
# the main thread, and Swift ends the process when it runs elsewhere. The compiler does not see this.
found=$(swift_files Keyboard | matches 'requestSupplementaryLexicon[[:space:]]*(\{|\([^)])' || true)
[ -z "$found" ] || report "await requestSupplementaryLexicon() instead of passing a closure" "$found"

# 13. The recording of a dictation is the most private file of the app. Not every Mac says how a file is protected, so the
# test of it does not run everywhere.
recordings=Packages/EzraKit/Sources/EzraAudio/SavedSound.swift
[ -f "$recordings" ] || report "$recordings is gone; update this check"
grep -qE '\.protectionKey: FileProtectionType\.completeUnlessOpen$' "$recordings" ||
    report "$recordings must protect its files with completeUnlessOpen"
grep -qE 'isExcludedFromBackup = true$' "$recordings" || report "$recordings must keep its files out of backups"
found=$(matches "$logs" <<<"$recordings")
[ -z "$found" ] || report "$recordings must not log anything" "$found"
# Never in the App Group: the app and the keyboard each keep their own recordings to themselves.
found=$(swift_files App Keyboard Packages/EzraKit/Sources | grep -vxF "$recordings" | matches 'SoundFolder\(' |
    grep -vF 'SoundFolder(support.appending(path: "Recordings"))' |
    grep -vF 'DictationHost.swift' || true)
[ -z "$found" ] || report "recordings belong in the own folder of the app or of the keyboard" "$found"
grep -qF 'let own = URL.applicationSupportDirectory.' "$dictation" && grep -qF 'directory: own, app: directory' "$dictation" ||
    report "$dictation must keep dictations in the keyboard's own folder"

# 14. iOS replaces what it knows about the field on a thread of its own, and asking for it meanwhile ends the keyboard.
# `field` and `needsGlobe` in the keyboard wait for the end of that, so everything else has to use them.
for name in textDocumentProxy needsInputModeSwitchKey; do
    found=$(swift_files Keyboard | matches "(^|[^A-Za-z_])$name([^A-Za-z_]|$)" | grep -vE '^[^:]+:[0-9]+:[[:space:]]*//' || true)
    [ "$(grep -c "return $name$" <<<"$found")" = 1 ] && [ "$(wc -l <<<"$found")" -eq 1 ] ||
        report "only one place in the keyboard may ask iOS for $name" "$found"
done

[ "$failed" = 0 ] || exit 1
echo "Boundaries: ok"
