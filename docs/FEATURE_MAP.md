# Feature map

One row per feature: where the code is, which test covers it, and what a physical iPhone showed.

**Rules**

- Update the row in the pull request that changes the feature.
- Paths in *italics* are planned and do not exist yet. Remove the italics when the file lands.
- **Automated test** names a test that would fail if the feature broke.
- **Device proof** links to a file in `docs/device-runs/`. An empty cell means unproven. "n/a" means the Simulator or a unit test is enough.
- Status is Planned, Built (code and tests exist) or Proven (device proof exists too, or is n/a).

## Foundation

| Feature | Milestone | Code path | Automated test | Device proof | Status |
|---|---|---|---|---|---|
| Rename from one file | M0 | *`Config/AppIdentity.xcconfig`* | *`scripts/check-identity.sh`* | n/a | Planned |
| Keyboard cannot reach inference code | M0 | *`Packages/EzraKit/Package.swift`* | *`scripts/check-boundaries.sh`, `scripts/check-keyboard-binary.sh`* | n/a | Planned |
| Build without signing | M0 | *`project.yml`* | *`.github/workflows/ci.yml`* | n/a | Planned |

## Models and speech

| Feature | Milestone | Code path | Automated test | Device proof | Status |
|---|---|---|---|---|---|
| Model catalogue and tier choice | M1 | *`EzraInference/ModelCatalog.swift`* | *`ModelCatalogTests`* | | Planned |
| Download, resume and verify | M1 | *`App/EzraApp/ModelDownloader.swift`* | *`ModelVerificationTests`* | | Planned |
| Offline load, tokenizer included | M1 | *`EzraWhisperKit/WhisperKitEngine.swift`* | *`TokenizerPreflightTests`* | | Planned |
| Loading guard and crash marker | M1 | *`EzraInference/ModelLoadGuard.swift`* | *`ModelLoadGuardTests`* | | Planned |
| Background inference | M3 | *`EzraWhisperKit/WhisperKitEngine.swift`* | None possible in the Simulator | | Planned |
| Transcription during recording | M3 | *`App/EzraApp/DictationController.swift`* | *`ChunkedTranscriptionTests`* | | Planned |

## IPC

| Feature | Milestone | Code path | Automated test | Device proof | Status |
|---|---|---|---|---|---|
| Intent, status and acknowledgement | M2 | *`EzraIPC/IPCStore.swift`* | *`IPCContractTests`* | | Planned |
| No double insertion | M2 | *`EzraIPC/ReceiptStore.swift`* | *`DeliveryCrashTests`* | | Planned |
| Host restart recovery | M2 | *`EzraIPC/HostRecovery.swift`* | *`HostRecoveryTests`* | | Planned |
| Results deleted on time | M2 | *`EzraIPC/ResultStore.swift`* | *`RetentionTests`* | n/a | Planned |

## Keyboard

| Feature | Milestone | Code path | Automated test | Device proof | Status |
|---|---|---|---|---|---|
| Dictation Pad and states | M2 | *`Keyboard/EzraKeyboard/DictationPadView.swift`* | *`KeyboardStateTests`* | | Planned |
| QWERTY without Full Access | M2 | *`Keyboard/EzraKeyboard/QwertyView.swift`* | *`KeyLayoutTests`* | | Planned |
| Handoff and feature flag | M2 | *`Keyboard/EzraKeyboard/HostLauncher.swift`* | *`RouteDecisionTests`* | | Planned |
| Tap and push-to-talk | M2, M3 | *`Keyboard/EzraKeyboard/MicButton.swift`* | *`MicGestureTests`* | | Planned |
| Insert into the right field | M2 | *`EzraFormatting/InsertionPlanner.swift`* | *`InsertionPlannerTests`* | | Planned |
| Undo last insertion | M2 | *`EzraFormatting/UndoPlanner.swift`* | *`UndoPlannerTests`* | | Planned |
| Haptics | M2 | *`Keyboard/EzraKeyboard/Haptics.swift`* | None possible in the Simulator | | Planned |
| Memory under 30 MB steady, 45 MB peak | M2 | All keyboard code | None possible in the Simulator | | Planned |

## Text

| Feature | Milestone | Code path | Automated test | Device proof | Status |
|---|---|---|---|---|---|
| Prompt and Dictation modes | M2 | *`EzraFormatting/TranscriptFormatter.swift`* | *`TranscriptFormatterTests`* | n/a | Planned |
| Spoken commands | M2 | *`EzraFormatting/SpokenCommands.swift`* | *`SpokenCommandTests`* | n/a | Planned |
| Personal glossary | M2 | *`EzraFormatting/Glossary.swift`* | *`GlossaryTests`* | n/a | Planned |

## Session and setup

| Feature | Milestone | Code path | Automated test | Device proof | Status |
|---|---|---|---|---|---|
| 15-minute sliding timeout, 60-minute cap | M3 | *`App/EzraApp/SessionPolicy.swift`* | *`SessionPolicyTests`* | | Planned |
| Warm recording with capture flag | M3 | *`EzraAudio/CaptureEngine.swift`* | *`CaptureGateTests`* | | Planned |
| Live Activity with Stop | M3 | *`Widgets/EzraLiveActivity/`* | *`SessionPolicyTests`* | | Planned |
| Interruption ends the session | M3 | *`App/EzraApp/SessionController.swift`* | *`SessionInterruptionTests`* | | Planned |
| Onboarding | M1, M2 | *`App/EzraApp/Onboarding/`* | *`OnboardingUITests`* | | Planned |

Package paths are short for `Packages/EzraKit/Sources/` and `Packages/EzraWhisperKit/Sources/`.
