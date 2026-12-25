# Ezra

An offline Whisper dictation keyboard for iOS. The keyboard records, transcribes and inserts by itself. The app holds the models, the settings and what was learned.

Trust is built in four layers. Fix a problem in the lowest layer that can hold it:

1. Architecture: package boundaries make the mistake impossible.
2. Static checks: `scripts/verify.sh` catches it.
3. Real verification: a test or a device run proves it, recorded in `docs/FEATURE_MAP.md`.
4. Prose: this file, for what the first three cannot enforce.

## Commands

- Generate the project: `xcodegen generate`. Never edit or commit `.xcodeproj`.
- Before handing work back: `scripts/verify.sh`.
- UI tests: `gh workflow run ui-tests.yml --ref <branch>` runs them on GitHub. Do not run `scripts/ui-tests.sh` on a Mac that is in use: its Simulator has overloaded one.

## Rules

- Identity (names, bundle IDs, App Group, URL scheme) lives only in `Config/AppIdentity.xcconfig`. Signing lives only in the git-ignored `Config/LocalSigning.xcconfig`.
- The keyboard links `EzraIPC`, `EzraFormatting`, `EzraAudio`, `EzraDictation` and `EzraWhisper` only. It is UIKit only, and WebKit is in `WebMicrophone.swift` alone. iOS ends it at 77 MB.
- The keyboard never opens the app for a dictation and never uses the network.
- The older way, in which the app records for the keyboard, stays in the code and tested, behind `EzraFeatureFlags.dictatesInKeyboard`.
- Only `EzraWhisperKit` imports WhisperKit.
- Every IPC file has one writer. Before changing the contract, read section 5 of `ARCHITECTURE_AND_PLAN.md` and walk through a crash at each step.
- Never log, upload, or keep a transcript or audio past the lifetime in the architecture document.
- No private Apple APIs. No new dependency without a maintainer's approval.
- The Simulator proves nothing about memory, haptics, the Neural Engine, background work or handoff. Use the `device-proof` skill, and leave the device cell empty until a phone has shown it.
- Update `docs/FEATURE_MAP.md` in the same pull request as the behaviour.

## Where to look

- State, limits and next steps: `docs/PROGRESS.md`
- Design and IPC contract: `ARCHITECTURE_AND_PLAN.md`
- Behaviour, haptics and keyboard memory rules: `docs/UX_AND_QOL.md`
- Current milestone and acceptance criteria: `docs/MILESTONES.md`
