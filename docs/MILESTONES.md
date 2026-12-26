# Milestones

Each milestone is done when every criterion is met and the [feature map](FEATURE_MAP.md) shows the evidence. Work lands through reviewed pull requests with passing CI. Physical-device results follow the `device-proof` skill and go in `docs/device-runs/`.

| Milestone | Needs a physical iPhone | Blocks |
|---|---|---|
| M0 Scaffold | No | M0.5 |
| M0.5 Hardware validation | iPhone 12 on iOS 27 | Release |
| M1 Whisper in the app | iPhone 12 and one newer iPhone | M2 |
| M2 Keyboard and IPC | iPhone 12 | M3 |
| M3 Warm session | iPhone 12 | M4 |
| M4 Release quality | iPhone 12 and one newer iPhone | Release |

## M0: repository and scaffold

Build the project so that anyone can clone it, generate it and test it without an Apple account.

**Deliverables**

- `project.yml` with the `EzraApp` and `EzraKeyboard` targets, iOS 18.0, Swift 6 language mode.
- `Config/AppIdentity.xcconfig`, with an optional include of `Config/LocalSigning.xcconfig`.
- `Packages/EzraKit` and `Packages/EzraWhisperKit`, with WhisperKit pinned to exactly 1.2.0.
- A UIKit keyboard that types one test character and has a globe key.
- `scripts/verify.sh` with the checks listed in the architecture document, section 9.
- `.github/workflows/ci.yml`.

**Acceptance criteria**

- [x] On a clean clone with no signing file, `xcodegen generate` and `scripts/verify.sh` pass.
- [x] CI passes with `CODE_SIGNING_ALLOWED=NO` and no secrets.
- [x] The app and keyboard run in the iOS 27.2 Simulator, and the keyboard types its character.
- [x] Building with a different `APP_BUNDLE_ID_BASE` changes both bundle IDs, the App Group and the URL scheme owner in the built products, with no other edit. `scripts/check-identity.sh` repeats this on every run.
- [x] Each static check has been seen to fail: import WhisperKit in the keyboard, add a dependency to `EzraKit`, and hard-code the App Group. Undo each one afterwards.

The Live Activity extension is not part of M0. Its bundle ID suffix, `.liveactivity`, is reserved.

## M0.5: hardware validation spike (gate)

Prove the assumptions the Simulator cannot show. M1 to M4 are being built before this is done, so a failure here can force a redesign of finished work. Write the code on a throwaway branch that is never merged. Only the evidence is merged.

**Before starting**

- A physical iPhone 12 running iOS 27. The background Neural Engine rule does not exist on earlier versions.
- A developer team that can sign App Groups and the Background Inference entitlement.

| # | Question | Pass | If it fails |
|---|---|---|---|
| 1 | Can Whisper use the Neural Engine in the background while the microphone is open? | 10 dictations of 10 seconds finish in the background, each within twice the foreground time | Test CPU only. If `base.en` on the CPU is slower than real time, redesign the warm session before M1. |
| 2 | Can our team sign the Background Inference entitlement, and does the build still run on iOS 18 to 26? | A signed build installs and runs | Same as 1 |
| 3 | How much memory does the first model load take? | Peak stays under 75% of the launch value of `os_proc_available_memory()` for at least one `small.en` variant | Default 4 GB phones to `base.en` |
| 4 | Does the crash marker work? | After a forced kill during loading, with the app on screen, the next launch offers a smaller model and does not repeat the load | Fix before M1; there is no fallback |
| 5 | How can a UIKit keyboard open the app? | At least one public method opens it from Notes, Messages and Safari | Turn off `coldHandoffEnabled` |
| 6 | How does the user get back? | The swipe works; record whether a back arrow appears | Record only |
| 7 | Do keyboard haptics fire while the app records? | Every event in the haptics table is felt, with Full Access on | Rely on visual feedback |
| 8 | Does `documentIdentifier` survive hiding the keyboard, switching apps and the handoff? | Same value for the same field, different value for another field | Always show the chip after a handoff |
| 9 | What does an empty UIKit keyboard cost? | Under 15 MB | Revise the budget from the measured number |
| 10 | Does the session survive 15 minutes behind other apps, with Keep microphone ready at 15 minutes? | The microphone still delivers audio, and the app was not suspended | Remove the choices that are too long |

For question 5, test these in order and record each result:

1. `extensionContext.open(_:)`. Apple documents it for other extension types only.
2. `UIApplication.open(_:options:completionHandler:)`, reached through the responder chain.
3. A SwiftUI `Link` in a hosting controller. It breaks the UIKit-only rule, so use it only as a comparison. Adopting it needs a maintainer decision and a memory measurement.

**Acceptance criteria**

- [ ] All ten questions have a recorded answer with raw numbers.
- [ ] The architecture document is updated wherever a result contradicts it.
- [ ] Maintainers record a decision to continue, change the design or stop.

## M1: Whisper in the app

**Deliverables**

- Model catalogue and manifest: exact Hugging Face commits, file sizes and SHA-256, including the tokenizer files.
- Background downloader with resume, verification and deletion.
- `SpeechEngine`, the WhisperKit engine and a fake engine for tests.
- Loading guard: memory check, marker, smaller-model fallback.
- Recording and transcription inside the app.
- A second CI job that builds and tests on an iOS 18 Simulator, using GitHub's `macos-15` image.

**Acceptance criteria**

- [x] A changed, missing or cut-off file is rejected, including `tokenizer.json`. `ModelInstallerTests` and `TokenizerPreflightTests` repeat this on every run.
- [ ] After setup, with the app deleted from memory and airplane mode on, dictation works.
- [ ] A network capture of a dictation shows no requests.
- [ ] Every row of the profiling table below is filled in.
- [ ] The default model for 4 GB phones is chosen from those numbers and recorded.

**Shown so far, without an iPhone**

- The download, pause, continue after a relaunch, verification, transcription of recorded speech, and recovery from a process killed while loading all work in the iOS 27.2 Simulator with `tiny.en`.
- On a Mac with networking denied to the process, `tiny.en` loads with its tokenizer and transcribes speech. `RealModelTests` describes how to repeat it. This does not replace the two network criteria above, which are about the app on a phone.
- The real microphone is unproven. The Simulator could not open an audio input, also not for an app without any Ezra code.
- The iOS 18 CI job is not written yet.

**Profiling table (iPhone 12, plus one newer iPhone)**

| Model | First load time and peak | Warm load time | Memory while ready | 10 s clip | 30 s clip | 120 s clip |
|---|---|---|---|---|---|---|
| `base.en` | | | | | | |
| `small.en_217MB` | | | | | | |
| `small.en` | | | | | | |
| `large-v3-v20240930_626MB` (newer iPhone only) | | | | | | |

Also record the thermal state after 10 dictations in a row, and errors on a fixed set of technical prompts.

## M2: keyboard and IPC

**Deliverables**

- The IPC contract, with every crash case in the architecture document covered by a test.
- QWERTY, and a view for dictation. The Dictation Pad of M2 was replaced in M4 by the listening sheet.
- Handoff behind `EzraFeatureFlags.coldHandoffEnabled`.
- Formatter, filler words, spoken commands and glossary.
- Insertion, spacing, undo and the "Insert last dictation" chip.
- Haptics and the missing-Full-Access state.
- The `ipc-change` skill.

**Acceptance criteria**

- [x] No test sequence of crashes, repeats or lost notifications inserts a result twice. `CrashTests` has a test for each row of the crash table, and `NoDuplicateTests` runs 320 random sequences and a race between four keyboards.
- [x] Undo never removes text it did not insert. `LastInsertionTests` and `DictationUITests`.
- [x] With Full Access off, QWERTY types and the microphone explains what is missing. `TypingUITests`.
- [x] With the flag off, no code path opens the app, and the keyboard is still usable. `HandoffFlagTests` walks through every state, and `check-boundaries.sh` allows opening links in one file only.

**Shown so far, without an iPhone**

- `scripts/ui-tests.sh` creates a new Simulator (iPhone SE, 3rd generation, iOS 27.2) and checks the inserted text for typing, filler words on and off, undo, cancel, the glossary, the handoff and missing Full Access. The app uses a fake speech engine and recorded levels there, so these tests say nothing about the microphone or Whisper.
- The keyboard opens the app from the Settings app, and the text is inserted once. iOS gives the field a new identifier during the handoff, so the text arrives through "Insert last dictation" and not by itself. Whether a phone does the same decides how good the handoff feels.
- The SDK declares `documentIdentifier` as never nil, but it was nil for a moment while text changed, and that crashed the keyboard. The keyboard now treats it as an unknown field.
- `HandoffFlagTests` covers the flag. A build with the flag off was not tried by hand.
- On an iPhone 18 Pro Simulator, where iOS draws its own globe under the keyboard, Ezra shows no second one. No UI test covers this: `scripts/ui-tests.sh` uses a phone with a home button.
- The UI tests do not run on every pull request. The `ui-tests` workflow runs them on GitHub, on as many as four machines, when it is started for a branch.

**Device checklist (iPhone 12)**

- [ ] Dictate through the handoff into Notes, Messages and Safari.
- [ ] Keyboard memory is under 30 MB in both views and under 45 MB at peak.
- [ ] Memory returns to its starting level after showing and hiding the keyboard 50 times.
- [ ] Force-quit the app while transcribing; the keyboard reports it and nothing is inserted later.
- [ ] Haptics match the table, with Full Access on and off.

## M3: warm session and Live Activity

Since December 2026 the keyboard dictates by itself, without a session, and this milestone is about the way that is switched off (`EzraFeatureFlags.dictatesInKeyboard`). What replaces its device checklist is "Dictation in the keyboard" in the [release checklist](RELEASE_CHECKLIST.md).

**Deliverables**

- Session with sliding timeout, 60-minute cap and capture flag.
- Transcription in chunks during recording.
- `EzraLiveActivity` extension with countdown and Stop.
- Interruption, expiry and restart handling.
- App Review notes and the `app-review` skill.

**Acceptance criteria**

- [x] With a test clock: 15 minutes without use ends the session, use extends it, and 60 minutes always ends it. `WarmSessionTests`.
- [x] A dictation running at the cap finishes, and then the session ends. `WarmSessionTests`.
- [x] No audio outside a dictation reaches the disk. `WarmSourceTests` shows that only 0.4 seconds stay in memory. The recording of a dictation is in a file since December 2026, and only `SoundWriter` writes it: `SavedSoundTests`.

**Shown so far, without an iPhone**

- `SpeechChunkerTests` and `DictationProcessorTests` show that chunks are transcribed while the recording goes on, that no sample is lost or used twice, and that memory holds at most 28 seconds of audio waiting for a cut.
- `SessionStatusTests` and the random sequences in `NoDuplicateTests` cover sessions that end by time, by Stop, by an interruption and with the process.
- In the iOS 27.2 Simulator, with made-up audio and a made-up transcript, one session held several dictations, and one of them was started, transcribed and delivered while another app was on screen. The app also stopped answering there for many seconds. A likely reason is that made-up audio does not count as recording, so iOS pauses the app, but this was not proven. The Simulator cannot answer the question of background recording.
- iOS accepted the Live Activity in the Simulator, and its small form was seen in the Dynamic Island. Nobody has seen the large forms or pressed its Stop button yet.

**Device checklist (iPhone 12)**

- [ ] 10 dictations in a row from other apps, with no app switch.
- [ ] Time from stop to inserted text for 5, 30 and 120 seconds of speech.
- [ ] A phone call during recording ends the session. The keyboard says so at once, and the text of what was said before arrives.
- [ ] Stop in the Live Activity turns off the orange indicator.
- [ ] The session works with Live Activities disabled.
- [ ] The Live Activity looks right on the Lock Screen and in the Dynamic Island, and says "Session ended" after the app was force-quit.
- [ ] Music in another app goes on during a session, and the recording is still good enough.
- [ ] Connecting and disconnecting a headset ends the session with a clear message.
- [ ] Dictations longer than 30 seconds, with and without pauses, in a quiet and in a loud room: no words lost at the seams.
- [ ] Battery use over a 15-minute session.
- [ ] Opening the camera and a large game: record whether iOS closes Ezra, and check that the keyboard recovers.

## M4: release quality

**Deliverables**

- [x] VoiceOver labels and hints, Dynamic Type and Reduce Motion in the app and the keyboard.
- [x] String catalogs for all three targets. English is the only language so far.
- [x] Low storage, restart and iOS update handling.
- [x] Privacy manifests, [privacy policy](PRIVACY.md) and [release checklist](RELEASE_CHECKLIST.md).
- [x] Keyboard first: the keyboard opens with QWERTY and dictates on a listening sheet. The app has the pages Home, Models and Customize, and no recorder of its own.
- [x] Hold to talk, the space bar as a trackpad, a swipe on delete for a word, and a full stop with two spaces.
- [x] [Holding a key](UX_AND_QOL.md#holding-a-key): accents on letters and symbols on 123, in one bar above the finger.
- [x] [Split keys](UX_AND_QOL.md#split-keys) with the phone on its side: two halves with a gap in the form of a V, and a switch in the app.
- [x] Colours, haptic strength and shorter sessions as choices in the app.
- [x] One set of dark and orange colours for the app, the keyboard and the Live Activity.
- [x] A [look](UX_AND_QOL.md#look) for the keyboard that goes with iOS's own: one surface without a step to the grey around it, lit keys, a quiet bar, the buttons of the listening sheet near the thumbs, and movements that follow Reduce Motion.
- [x] [Live words](UX_AND_QOL.md#live-words): the listening sheet shows what the app has understood so far, and a switch turns that off.
- [x] Onboarding: a first launch page by page, with ticks that follow the state of the iPhone, and a home page that shows only what is missing.
- [x] App icon.
- [ ] TestFlight build and App Review submission.

**Acceptance criteria**

- [ ] VoiceOver users can complete onboarding, dictate, undo and stop a session.
- [ ] On an iPhone with iOS 18, 26 and 27: Open Settings lands on the app's page, each switch gives its tick, and the flow goes on where it was after iOS ended the app.
- [ ] After a restart, the first dictation works without opening Ezra.
- [ ] After an update of iOS or of the app, the model is prepared again in the foreground, not during a dictation.
- [ ] With too little storage, the download stops with a clear message and leaves no partial model.
- [ ] Every v1 row in the feature map has automated or device proof.
- [ ] TestFlight testers have used it on iOS 18, 26 and 27.

**Shown so far, without an iPhone**

- `ModelInstallerTests`: a first download that does not fit is refused before anything is written. A paused one needs space only for the rest, and keeps what it has.
- `OnboardingUITests`: a new user comes from the first page to a home page with four ticks, with the real question for the microphone and the real switches in the Settings of the iOS 27.3 Simulator. Whoever refuses everything, or does not want to speak on the last step, comes to the home page too. The download, the microphone and the speech are made up.
- `ModelLoadGuardTests`: with another iOS version, the next load counts as a long one and first compares every file with its hash. A damaged file never reaches the engine. A restart alone changes nothing. A load that runs or starts while the app is off screen is not blamed if the app ends there.
- `StoreTests` and `HostRelaunchTests`: a new process repairs a damaged status, ends the old session, and deletes damaged results and text that was still being written.
- `scripts/check-privacy.sh` and `scripts/update-strings.sh --check` run in `scripts/verify.sh`.
- In the iOS 27.2 Simulator the app opened, and its first screen could be read at the largest text size. The keyboard was looked at in that size with iOS 27.3, upright and on its side: the symbols on shift and delete were larger than their keys, and now are not. Nobody has checked the other screens at that size, or used VoiceOver or Reduce Motion.
- In the last full run of `scripts/ui-tests.sh`, with the new look, on a new iPhone SE Simulator with iOS 27.3, all 18 UI tests passed, among them the ones that measure the buttons of the keyboard and the one for the keyboard test switch. The test for the pad in landscape also passed on an iPhone 18 Pro Simulator, which has less room.
- The three pages of the app were looked at in light and dark mode on an iPhone 18 Pro Simulator. The large forms of the Live Activity have not been seen.
- The new look of the keyboard was compared with the old one on an iPhone 17e Simulator with iOS 27.3: letters, numbers, shift, a pressed key, the shortcuts, Undo and the listening sheet, in light and dark mode, and letters and sheet also in landscape in dark mode. No edge showed between the keyboard and iOS's grey, and iOS's own microphone key was gone. On iOS 18 and 26, iOS draws another grey, and nobody has looked at it there.
- On an iPhone 12 Pro Max with iOS 27.3.1, the keyboard was light in Settings in light mode and dark in Ezra, which was dark, and no edge showed between it and iOS's grey.
- `DictationUITests` sees live words in the listening sheet, upright, on its side and in a light app after the handoff, and checks that no part of the sheet covers another. Only the final text is inserted. With the switch off, and when drafts fail in the middle, the large waveform is there instead. The speech and the drafts are made up. The largest text size is not among these tests, and nobody has looked at the movements yet.
- On a width of 320 points, tried once with the keyboard made narrower by hand, every button measured at least 44 by 44 points, also with the keyboard test in the shortcuts, and nothing overlapped.
- `leaks` found the same blocks in the keyboard (about 40, under 2 KB) before and after the listening sheet was opened and closed 12 times under a UI test, so the sheet leaks nothing. In an earlier run with allocation stacks on, every block but one of 32 bytes came from iOS: the Objective-C runtime loading Apple's accessibility code, and a closed UIKit session.
- The new look costs the keyboard no memory in steady use: the same UI test measured 30 MB with the keys, 31 MB after 12 listening sheets and 28 MB with the sheet open, before and after the change. The peak was 35 MB instead of 34. This was one run each, in the Simulator in a Debug build. The Simulator counts memory differently from a phone, so the device check stays open.
- `HoldRowTests` and `HoldMenuTests` check the bar above a held key on screens of 320 to 440 points, and on two sizes of a phone on its side. It stays inside the keyboard and above its key. Wherever on the key the finger lands, letting go without a slide types the plain letter. `HoldRowUITests` types with it in the real keyboard.
- Two fingers at once, a phone that turns and an app that is left under a held key were tried once on an iPhone SE and an iPhone 17e Simulator, with tests that are not kept because they need private API. No letter was lost or typed twice.
- The bar was looked at on an iPhone 17e Simulator with iOS 27.3, in light and dark mode, upright and on its side, over e, n, u, 123 and the keys at both edges. Nobody has looked at it on a screen of 320 points, at the largest text size, or used it with VoiceOver. The VoiceOver actions of the letters, 123 and Shift were read and run by a test, not by ear.
- After the bar had opened and closed 3 times and then 20 more, `leaks` found the same 43 blocks (1,376 bytes) in the keyboard, the peak stayed at 37 MB, and no label of a closed bar was left. The keyboard used 27 MB before and 29 MB after the 20. This was one run in the Simulator in a Debug build.
- Reading the settings and glossary again after an unlock has no automated test, because that code is in the app target.

**Device checklist:** Part 1 of the [release checklist](RELEASE_CHECKLIST.md).
