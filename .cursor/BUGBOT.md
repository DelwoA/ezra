# Review rules for Ezra

Ezra is an offline dictation keyboard for iOS, in Swift 6. The keyboard extension records, transcribes and inserts text. The app holds the models and the settings. CI runs `scripts/verify.sh` (format, imports, tests, builds), so report what it cannot see: wrong behaviour, crashes, memory, privacy.

## Keyboard memory (`Keyboard/`, `Packages/EzraWhisper`)

- iOS ends the keyboard at about 77 MB. The budget is 30 MB in steady use, 45 MB at peak and 60 MB during a dictation. Flag a cache, buffer or list without a limit, and any image decoded at full size.
- The process is reused, so leaks add up. Flag retain cycles, and timers, observers, tasks or views that outlive the keyboard or panel that made them.
- The speech model and the microphone page must go when the keyboard leaves the screen or iOS warns about memory, but not in the middle of a dictation.
- UIKit only. No SwiftUI, blur, masks or offscreen rendering.

## Privacy

- Audio and text stay on the iPhone. The keyboard never uses the network. In the app, only `ModelDownloader.swift` does, to download models.
- A recording is in a protected file only until its text is ready, or for a day at most after a failure. Flag code that keeps audio or text longer than section 5.6 of `ARCHITECTURE_AND_PLAN.md` allows, or puts a recording in the App Group or a backup.
- Never log audio, transcripts, typed words or copied text, also not in errors, assertions or crash messages.
- In a field for a password, a code or a card, nothing is learned, suggested or added to the clipboard history by itself.

## Threads

- UIKit and `textDocumentProxy` belong to the main actor. In the keyboard, read the proxy only through `field`.
- No file access, transcription or other slow work on the main actor: a key press must never wait.
- The audio tap runs on an audio thread. Its closure is made in a `nonisolated` function, and it starts no task for each buffer.
- After each `await`, check that the dictation, field or view is still the same one.

## Files shared by the app and the keyboard (`EzraIPC`)

- Each file has one writer. Either process can stop between two lines, and any notification can be lost. Flag a step that then loses a recording or inserts a text twice.

## Tests

- Changed behaviour needs a test in the package's `Tests` folder that fails without the change. Changes to `EzraIPC` also need tests for a crash after each write and for a lost signal.
- Flag a test that is removed, skipped or weakened without a reason in the pull request.
- The Simulator proves nothing about memory, haptics or the Neural Engine. Flag such a claim without a run on an iPhone.
