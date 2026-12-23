# Feature map

One row per feature: where the code is, which test covers it, and what a physical iPhone showed.

**Rules**

- Update the row in the pull request that changes the feature.
- Paths in *italics* are planned and do not exist yet. Remove the italics when the file lands.
- **Automated test** names a test that would fail if the feature broke.
- **Device proof** links to a file in `docs/device-runs/`. An empty cell means unproven. "n/a" means the Simulator or a unit test is enough.
- Status is one of:
  - Planned: no code yet.
  - Started: the logic and its tests exist, but the app or keyboard does not use it yet.
  - Built: it works in the app or keyboard, and tests cover it.
  - Proven: built, and device proof exists or is n/a.

## Foundation

| Feature | Milestone | Code path | Automated test | Device proof | Status |
|---|---|---|---|---|---|
| Rename from one file | M0 | `Config/AppIdentity.xcconfig`, `EzraIPC/AppIdentity.swift` | `scripts/check-identity.sh`, `AppIdentityTests` | n/a | Proven |
| Keyboard cannot reach inference code | M0 | `Packages/EzraKit/Package.swift`, `project.yml` | `scripts/check-boundaries.sh`, `scripts/check-keyboard-binary.sh` | n/a | Proven |
| Build without signing | M0 | `project.yml`, `scripts/build-simulator.sh` | `scripts/verify.sh` | n/a | Proven |

## Models and speech

| Feature | Milestone | Code path | Automated test | Device proof | Status |
|---|---|---|---|---|---|
| Model catalogue and tier choice | M1 | `EzraInference/ModelCatalog.swift`, `EzraInference/Device.swift`, `scripts/update-model-manifest.py` | `ModelCatalogTests`, `BundledCatalogTests`, `DeviceTests` | | Built |
| Download, resume and verify | M1 | `EzraInference/ModelDownloader.swift`, `EzraInference/ModelInstaller.swift`, `EzraInference/FileVerifier.swift` | `ModelDownloaderTests`, `ModelInstallerTests` | | Built |
| Low storage before and during a download | M4 | `EzraInference/ModelStorage.swift`, `EzraInference/ModelInstaller.swift`, `App/EzraApp/Views/ModelsView.swift` | `ModelInstallerTests` | | Built |
| Model checked and prepared again after an iOS update | M4 | `EzraInference/ModelLoadGuard.swift`, `App/EzraApp/ModelLibrary.swift` | `ModelLoadGuardTests`; the app's message has no test | | Built |
| Model storage and deletion | M1 | `EzraInference/ModelStorage.swift`, `App/EzraApp/ModelLibrary.swift` | `ModelInstallerTests` | | Built |
| Offline load, tokenizer included | M1 | `EzraWhisperKit/WhisperKitSpeechEngine.swift`, `EzraWhisperKit/OfflineConfiguration.swift`, `EzraInference/FileVerifier.swift` | `TokenizerPreflightTests`, `OfflineConfigurationTests`, `WhisperKitSpeechEngineTests`; `RealModelTests` on request | | Built |
| Loading guard and crash marker | M1 | `EzraInference/ModelLoadGuard.swift` | `ModelLoadGuardTests`, `LoadPlanTests` | | Built |
| Microphone capture | M1 | `EzraAudio/MicrophoneSource.swift` | None: the Simulator could not open an audio input. Conversion is covered by `SampleConverterTests`. | | Started |
| Recording, level and 5-minute limit | M1 | `EzraAudio/DictationRecorder.swift`, `EzraAudio/AudioLevel.swift` | `DictationRecorderTests`, `AudioLevelTests` | | Built |
| Dictation inside the app | M1 | `App/EzraApp/DictationController.swift`, `EzraInference/DictationProcessor.swift` | `DictationProcessorTests` | | Built |
| Background inference | M3 | `EzraWhisperKit/WhisperKitSpeechEngine.swift`, `App/EzraApp/DictationController.swift` | None possible in the Simulator | | Started |
| Transcription during recording | M3 | `EzraAudio/SpeechChunker.swift`, `EzraInference/DictationProcessor.swift`, `App/EzraApp/DictationController.swift` | `SpeechChunkerTests`, `DictationProcessorTests` | | Built |

## IPC

| Feature | Milestone | Code path | Automated test | Device proof | Status |
|---|---|---|---|---|---|
| Intent, status and acknowledgement | M2 | `EzraIPC/Records.swift`, `EzraIPC/DictationClient.swift`, `EzraIPC/HostSession.swift`, `EzraIPC/DarwinNotifications.swift`, `App/EzraApp/KeyboardLink.swift` | `DictationFlowTests`, `CrashTests`, `StoreTests`, `IntentTests`, `DarwinNotificationTests`, `DictationUITests` | | Built |
| No double insertion | M2 | `EzraIPC/KeyboardStore.swift`, `EzraIPC/Delivery.swift`, `EzraIPC/DictationClient.swift` | `NoDuplicateTests`, `CrashTests`, `StoreTests`, `DeliveryTests`, `DictationUITests` | | Built |
| Host restart recovery | M2 | `EzraIPC/Records.swift`, `EzraIPC/HostSession.swift` | `HostRelaunchTests`, `CrashTests`, `StoreTests` | | Built |
| Results deleted on time | M2 | `EzraIPC/HostStore.swift`, `App/EzraApp/KeyboardLink.swift` | `StoreTests`, `DictationFlowTests` | n/a | Built |
| Session state for the keyboard | M3 | `EzraIPC/Records.swift`, `EzraIPC/HostSession.swift`, `App/EzraApp/KeyboardLink.swift` | `SessionStatusTests`, `NoDuplicateTests` | | Built |
| Live level for the waveform | M2 | `EzraIPC/IPCFiles.swift`, `Keyboard/EzraKeyboard/WaveformView.swift` | `MeterTests` | | Built |

## Keyboard

| Feature | Milestone | Code path | Automated test | Device proof | Status |
|---|---|---|---|---|---|
| Dictation Pad and states | M2 | `Keyboard/EzraKeyboard/DictationPadView.swift`, `Keyboard/EzraKeyboard/TopBar.swift`, `Keyboard/EzraKeyboard/KeyboardStatus.swift` | `DictationFlowTests`, `DictationUITests` | | Built |
| QWERTY without Full Access | M2 | `Keyboard/EzraKeyboard/KeyGridView.swift`, `EzraFormatting/KeyLayout.swift` | `KeyLayoutTests`, `ShiftStateTests`, `DeleteRepeatTests`, `TypingUITests` | | Built |
| Handoff and feature flag | M2 | `EzraIPC/EzraFeatureFlags.swift`, `EzraIPC/HandoffLink.swift`, `Keyboard/EzraKeyboard/HostLauncher.swift` | `HandoffFlagTests`, `scripts/check-boundaries.sh`, `DictationUITests` | | Built |
| Tap to start and stop | M2 | `Keyboard/EzraKeyboard/DictationPadView.swift` | `DictationFlowTests`, `DictationUITests` | | Built |
| Push-to-talk | M3 | *`Keyboard/EzraKeyboard/MicButton.swift`* | *`MicGestureTests`* | | Planned |
| Insert into the right field | M2 | `EzraIPC/DictationClient.swift`, `EzraFormatting/InsertionSpacing.swift` | `DeliveryTests`, `CrashTests`, `InsertionSpacingTests`, `OneLineTests`, `DictationUITests` | | Built |
| Undo last insertion | M2 | `EzraFormatting/LastInsertion.swift`, `Keyboard/EzraKeyboard/KeyboardViewController.swift` | `LastInsertionTests`, `DictationUITests` | | Built |
| Haptics | M2 | `Keyboard/EzraKeyboard/Haptics.swift` | None possible in the Simulator | | Built |
| Memory under 30 MB steady, 45 MB peak | M2 | All keyboard code | None possible in the Simulator | | Planned |

## Text

| Feature | Milestone | Code path | Automated test | Device proof | Status |
|---|---|---|---|---|---|
| Prompt and Dictation modes | M2 | `EzraFormatting/TranscriptFormatter.swift`, `EzraFormatting/FillerRemover.swift` | `TranscriptFormatterTests`, `DictationUITests` | n/a | Proven |
| Spoken commands | M2 | `EzraFormatting/SpokenCommands.swift` | `SpokenCommandTests` | n/a | Proven |
| Personal glossary | M2 | `EzraFormatting/Glossary.swift`, `EzraFormatting/GlossaryStore.swift`, `App/EzraApp/GlossaryLibrary.swift`, `App/EzraApp/Views/GlossaryView.swift` | `GlossaryTests`, `GlossaryStoreTests`, `DictationUITests` | n/a | Proven |

## Session and setup

| Feature | Milestone | Code path | Automated test | Device proof | Status |
|---|---|---|---|---|---|
| 15-minute sliding timeout, 60-minute cap | M3 | `EzraAudio/WarmSession.swift`, `App/EzraApp/SessionController.swift` | `WarmSessionTests` | | Built |
| Warm recording with capture flag | M3 | `EzraAudio/WarmSource.swift` | `WarmSourceTests` | | Built |
| Live Activity with Stop | M3 | `Widgets/EzraLiveActivity/`, `Widgets/Shared/`, `App/EzraApp/SessionActivity.swift` | `scripts/check-live-activity-binary.sh`, `scripts/check-identity.sh`; no test presses Stop | | Built |
| Interruption or termination ends the session | M3 | `EzraAudio/MicrophoneSource.swift`, `App/EzraApp/SessionController.swift`, `App/EzraApp/AppDelegate.swift` | `WarmSourceTests`, `WarmSessionTests`, `SessionStatusTests` | | Built |
| Settings and keyboard setup guide | M1 | `App/EzraApp/Views/SettingsView.swift`, `App/EzraApp/AppSettings.swift` | `DictationUITests` covers the glossary and the sample field; the rest was checked by hand in the Simulator. | n/a | Started |
| Settings and glossary after a restart | M4 | `App/EzraApp/AppServices.swift`, `App/EzraApp/AppSettings.swift`, `App/EzraApp/GlossaryLibrary.swift` | None: app target only | | Started |
| Onboarding | M2 | *`App/EzraApp/Onboarding/`* | *`OnboardingUITests`* | | Planned |

## Accessibility, language and privacy

| Feature | Milestone | Code path | Automated test | Device proof | Status |
|---|---|---|---|---|---|
| VoiceOver labels, hints and announcements | M4 | `Keyboard/EzraKeyboard/KeyGridView.swift`, `Keyboard/EzraKeyboard/DictationPadView.swift`, `Keyboard/EzraKeyboard/TopBar.swift`, `App/EzraApp/Views/` | `ShiftStateTests` for caps lock; nothing checks the labels as a whole | | Started |
| Dynamic Type | M4 | `Keyboard/EzraKeyboard/Theme.swift`, `App/EzraApp/Views/AdaptiveRow.swift`, `App/EzraApp/Views/DictateView.swift` | None yet | | Started |
| Reduce Motion | M4 | `Keyboard/EzraKeyboard/WaveformView.swift`, `App/EzraApp/Views/WaveformView.swift`, `App/EzraApp/Views/DictateView.swift` | None yet | | Started |
| Strings ready for translation | M4 | `Localizable.xcstrings` in each target | `scripts/update-strings.sh --check` | n/a | Proven |
| Privacy manifests | M4 | `PrivacyInfo.xcprivacy` in each target | `scripts/check-privacy.sh` | n/a | Proven |

UI tests are in `UITests/` and run with `scripts/ui-tests.sh`. Package paths are short for `Packages/EzraKit/Sources/` and `Packages/EzraWhisperKit/Sources/`.
