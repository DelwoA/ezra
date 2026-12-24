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
| Build without signing | M0 | `project.yml`, `scripts/build-release.sh` | `scripts/verify.sh` | n/a | Proven |

## Models and speech

| Feature | Milestone | Code path | Automated test | Device proof | Status |
|---|---|---|---|---|---|
| Model catalogue and tier choice | M1 | `EzraInference/ModelCatalog.swift`, `EzraInference/Device.swift`, `scripts/update-model-manifest.py` | `ModelCatalogTests`, `BundledCatalogTests`, `DeviceTests` | | Built |
| Download, resume and verify | M1 | `EzraInference/ModelDownloader.swift`, `EzraInference/ModelInstaller.swift`, `EzraInference/FileVerifier.swift` | `ModelDownloaderTests`, `ModelInstallerTests` | | Built |
| Low storage before and during a download | M4 | `EzraInference/ModelStorage.swift`, `EzraInference/ModelInstaller.swift`, `App/EzraApp/Views/ModelsView.swift` | `ModelInstallerTests` | | Built |
| Model prepared again after an update of iOS or of the app, and its files checked after one of iOS | M4 | `EzraInference/ModelLoadGuard.swift`, `App/EzraApp/ModelLibrary.swift` | `ModelLoadGuardTests`; the app's message has no test | [The slow first load](device-runs/2026-12-24-first-load-after-an-update.md); the message is not yet shown on an iPhone | Built |
| Old prepared models deleted after an update of the app | M4 | `EzraInference/PreparedModels.swift`, `App/EzraApp/AppServices.swift` | `PreparedModelsTests` | | Built |
| Model storage and deletion | M1 | `EzraInference/ModelStorage.swift`, `App/EzraApp/ModelLibrary.swift` | `ModelInstallerTests` | | Built |
| Offline load, tokenizer included | M1 | `EzraWhisperKit/WhisperKitSpeechEngine.swift`, `EzraWhisperKit/OfflineConfiguration.swift`, `EzraInference/FileVerifier.swift` | `TokenizerPreflightTests`, `OfflineConfigurationTests`, `WhisperKitSpeechEngineTests`; `RealModelTests` on request | | Built |
| Loading guard and crash marker | M1 | `EzraInference/ModelLoadGuard.swift`, `App/EzraApp/ModelLibrary.swift` | `ModelLoadGuardTests`, `LoadPlanTests` | | Built |
| Language model list, download and deletion | M0.5 | `EzraInference/LanguageModelCatalog.swift`, `EzraInference/DownloadableModel.swift`, `App/EzraApp/LanguageModelTester.swift`, `scripts/update-model-manifest.py` | `LanguageModelCatalogTests`, `ModelInstallerTests`; `AppUITests` for the question before the download | | Built |
| llama.cpp engine | M0.5 | `EzraLlama/LlamaEngine.swift`, `EzraInference/LanguageModelEngine.swift`, `EzraInference/LanguageModelPrompt.swift` | `LlamaBuildTests`, `LlamaEngineTests`, `LanguageModelPromptTests`, `scripts/check-frameworks.sh`; `RealLanguageModelTests` on request | | Started |
| Language model test page | M0.5 | `App/EzraApp/Views/LanguageModelTestView.swift`, `App/EzraApp/Views/ReportCard.swift`, `App/EzraApp/LanguageModelTester.swift`, `App/EzraApp/BackgroundTime.swift`, `EzraInference/LanguageModelTest.swift`, `EzraInference/LanguageModelTestReport.swift`, `EzraInference/FixedSentence.swift` | `LanguageModelTestTests`, `FixedSentenceTests`, `ModelLoadGuardTests`; `AppUITests` opens the page. No test runs the model in the app, so leaving it and changing the speech model during a test need an iPhone | | Built |
| Microphone capture | M1 | `EzraAudio/MicrophoneSource.swift`, `EzraAudio/MicrophonePipe.swift` | `MicrophonePipeTests` for the way from the audio thread, `SampleConverterTests` for the conversion. The Simulator could not open an audio input, so nothing here shows the microphone itself | | Started |
| Recording, level and 5-minute limit | M1 | `EzraAudio/DictationRecorder.swift`, `EzraAudio/AudioLevel.swift` | `DictationRecorderTests`, `AudioLevelTests`, `CutOffTests` | | Built |
| A microphone that is taken away or goes silent ends the recording early and loses nothing | M4 | `EzraAudio/DictationRecorder.swift`, `EzraAudio/MicrophonePipe.swift`, `EzraAudio/InterruptionNotices.swift`, `EzraAudio/MicrophoneSource.swift`, `App/EzraApp/DictationController.swift`, `App/EzraApp/BackgroundTime.swift` | `CutOffTests`, `MicrophonePipeTests`, `InterruptionNoticesTests`, `DictationProcessorTests`; `DictationUITests` with made-up sound that is cut off. No test can show what iOS reports for a real call, or whether it lets the model run after one | | Built |
| The recording of a running dictation is in a protected file, outside every backup | M4 | `EzraAudio/SavedSound.swift`, `App/EzraApp/DictationController.swift`, `App/EzraApp/AppServices.swift` | `SavedSoundTests`, also on a full disk; `scripts/check-boundaries.sh` for the protection, the backup and the log, because not every Mac shows how a file is protected. No test can show that the file is closed while the iPhone is locked, or that writing never delays the sound | | Built |
| The text of a saved recording is written later, with the progress, and a recording that closed the app is not tried again by itself | M4 | `App/EzraApp/DictationController.swift`, `App/EzraApp/KeyboardLink.swift`, `App/EzraApp/SessionController.swift`, `EzraAudio/WarmSession.swift` | `SavedDictationTests` for what is tried, `WarmSessionTests` for the session meanwhile, `DictationUITests` with a made-up model. How long it takes needs an iPhone | | Built |
| Dictation run by the app | M1 | `App/EzraApp/DictationController.swift`, `EzraInference/DictationProcessor.swift` | `DictationProcessorTests`, `DictationUITests` | | Built |
| Background inference | M3 | `EzraWhisperKit/WhisperKitSpeechEngine.swift`, `App/EzraApp/DictationController.swift` | None possible in the Simulator | | Started |
| Transcription during recording | M3 | `EzraAudio/SpeechChunker.swift`, `EzraInference/DictationProcessor.swift`, `App/EzraApp/DictationController.swift` | `SpeechChunkerTests`, `DictationProcessorTests` | | Built |
| One transcription at a time, also between two dictations | M3 | `EzraInference/DictationProcessor.swift`, `App/EzraApp/DictationController.swift` | `DraftTests` | | Built |
| Drafts of a running dictation | M0.5 | `EzraInference/Drafts.swift`, `EzraInference/DraftRunner.swift`, `EzraInference/DictationAudio.swift`, `EzraAudio/SpeechChunker.swift`, `EzraWhisperKit/WhisperKitSpeechEngine.swift`, `App/EzraApp/DictationController.swift` | `DraftTests`, `DictationAudioTests`, `DraftPaceTests`, `SpeechChunkerTests`, `OfflineConfigurationTests`; `RealModelTests` on request | [2026-12-24](device-runs/2026-12-24-live-words-speed.md): iPhone 12 Pro Max, iOS 27.3.1, also behind another app. That was before drafts got pieces of at most 10 seconds | Built |
| Text for live words | M4 | `EzraInference/LiveText.swift`, `EzraInference/DictationAudio.swift`, `EzraInference/DraftRunner.swift` | `LiveTextTests`, `DictationAudioTests`, `DraftTests` | | Built |
| Live words end when the iPhone is too slow, hot or saving power | M4 | `EzraInference/DraftHealth.swift`, `EzraInference/Drafts.swift`, `App/EzraApp/DictationController.swift` | `DraftHealthTests`, `DraftTests`, `DictationUITests` with drafts that fail; no test reads the real heat or Low Power Mode | | Built |
| Live words test page | M0.5 | `App/EzraApp/Views/LiveWordsTestView.swift`, `App/EzraApp/Views/ReportCard.swift`, `App/EzraApp/LiveWordsTest.swift`, `EzraInference/DraftReport.swift`, `EzraInference/DictationCost.swift`, `EzraFormatting/ProcessFacts.swift` | `DraftReportTests`, `DictationCostTests`, `ProcessMemoryTests`; `DictationUITests` for the numbers with and without live words, the last dictation after a new start, and that no words appear | | Built |

## IPC

| Feature | Milestone | Code path | Automated test | Device proof | Status |
|---|---|---|---|---|---|
| Intent, status and acknowledgement | M2 | `EzraIPC/Records.swift`, `EzraIPC/DictationClient.swift`, `EzraIPC/HostSession.swift`, `EzraIPC/DarwinNotifications.swift`, `App/EzraApp/KeyboardLink.swift` | `DictationFlowTests`, `CrashTests`, `StoreTests`, `IntentTests`, `DarwinNotificationTests`, `DictationUITests` | | Built |
| No double insertion | M2 | `EzraIPC/KeyboardStore.swift`, `EzraIPC/Delivery.swift`, `EzraIPC/DictationClient.swift` | `NoDuplicateTests`, `CrashTests`, `StoreTests`, `DeliveryTests`, `DictationUITests` | | Built |
| The text of a recording that was cut off, or that came late, waits for up to a day, and is only offered after 10 minutes | M4 | `EzraIPC/Records.swift`, `EzraIPC/HostSession.swift`, `EzraIPC/HostStore.swift`, `EzraIPC/DictationClient.swift`, `App/EzraApp/KeyboardLink.swift` | `CutOffDeliveryTests`, `SavedDictationTests`, `NoDuplicateTests`, `DeliveryTests`, `StoreTests`, `HandoffFlagTests` | | Built |
| A dictation whose app was closed becomes a text once: "Get the text", one deciding function, one day in all | M4 | `EzraIPC/SavedSound.swift`, `EzraIPC/HostSession.swift`, `EzraIPC/HostStore.swift`, `EzraIPC/Records.swift`, `EzraIPC/DictationClient.swift`, `App/EzraApp/KeyboardLink.swift` | `SoundDecisionTests`, `SavedDictationTests`, `NoDuplicateTests`, `DictationUITests` | | Built |
| Host restart recovery | M2 | `EzraIPC/Records.swift`, `EzraIPC/HostSession.swift` | `HostRelaunchTests`, `CrashTests`, `StoreTests` | | Built |
| Results deleted on time | M2 | `EzraIPC/HostStore.swift`, `App/EzraApp/KeyboardLink.swift` | `StoreTests`, `DictationFlowTests`, `DeliveryTests`, `CutOffDeliveryTests` | n/a | Built |
| Session state for the keyboard | M3 | `EzraIPC/Records.swift`, `EzraIPC/HostSession.swift`, `App/EzraApp/KeyboardLink.swift` | `SessionStatusTests`, `NoDuplicateTests` | | Built |
| Live words on their way to the keyboard | M4 | `EzraIPC/Records.swift`, `EzraIPC/HostSession.swift`, `EzraIPC/DictationClient.swift`, `EzraIPC/IPCFiles.swift`, `App/EzraApp/DictationController.swift`, `App/EzraApp/KeyboardLink.swift`, `App/EzraApp/AppSettings.swift` | `LiveWordsTests`, `NoDuplicateTests`, `StoreTests`; `DictationUITests` for the app's side and the switch | | Built |
| Live level for the waveform | M2 | `EzraIPC/IPCFiles.swift`, `Keyboard/EzraKeyboard/WaveformView.swift` | `MeterTests` | | Built |

## Keyboard

| Feature | Milestone | Code path | Automated test | Device proof | Status |
|---|---|---|---|---|---|
| Keys first, listening sheet, states and messages | M2 | `EzraIPC/KeyboardNotice.swift`, `EzraIPC/DictationClient.swift`, `Keyboard/EzraKeyboard/ListeningSheetView.swift`, `Keyboard/EzraKeyboard/TopBar.swift`, `Keyboard/EzraKeyboard/KeyboardStatus.swift` | `KeyboardNoticeTests`, `DictationFlowTests`, `HandoffFlagTests`, `CutOffDeliveryTests`, `DictationUITests`, `TypingUITests` | | Built |
| Live words in the listening sheet | M4 | `EzraFormatting/LiveWords.swift`, `Keyboard/EzraKeyboard/WordsView.swift`, `Keyboard/EzraKeyboard/ListeningSheetView.swift`, `Keyboard/EzraKeyboard/WaveformView.swift`, `App/EzraApp/Views/CustomizeView.swift` | `LiveWordsTextTests`, `LineWindowTests`, `ListeningLayoutTests`, `SpeechHintTests`, `DictationUITests`; the look and the movements are checked by eye, also at the largest text size | | Built |
| QWERTY without Full Access | M2 | `Keyboard/EzraKeyboard/KeyGridView.swift`, `EzraFormatting/KeyLayout.swift` | `KeyLayoutTests`, `ShiftStateTests`, `DeleteRepeatTests`, `TypingUITests` | | Built |
| Handoff and feature flag | M2 | `EzraIPC/EzraFeatureFlags.swift`, `EzraIPC/HandoffLink.swift`, `Keyboard/EzraKeyboard/HostLauncher.swift`, `App/EzraApp/HandoffWindow.swift`, `App/EzraApp/Views/HandoffOverlayView.swift` | `HandoffFlagTests`, `scripts/check-boundaries.sh`, `DictationUITests` | | Built |
| "Get the text" above the keys, and a microphone that replaces nothing without a word | M4 | `EzraIPC/DictationClient.swift`, `Keyboard/EzraKeyboard/TopBar.swift`, `Keyboard/EzraKeyboard/KeyboardStatus.swift`, `Keyboard/EzraKeyboard/KeyboardViewController.swift` | `SavedDictationTests`, `CutOffDeliveryTests`, `KeyboardNoticeTests`, `DictationUITests` | | Built |
| Tap to start and stop | M2 | `Keyboard/EzraKeyboard/TopBar.swift`, `Keyboard/EzraKeyboard/ListeningSheetView.swift` | `DictationFlowTests`, `DictationUITests` | | Built |
| Hold to talk, slide left to cancel | M4 | `EzraFormatting/Gestures.swift`, `EzraIPC/DictationClient.swift`, `Keyboard/EzraKeyboard/TopBar.swift` | `MicHoldTests`, `HoldToTalkTests`, `DictationUITests` | | Built |
| Ready dot during a session | M4 | `EzraIPC/DictationClient.swift`, `Keyboard/EzraKeyboard/RoundButton.swift` | `KeyboardOptionsTests` for the state; the look is checked by eye | | Built |
| Space bar as a trackpad, full stop with two spaces, swipe on delete | M4 | `EzraFormatting/Gestures.swift`, `EzraFormatting/KeyLayout.swift`, `Keyboard/EzraKeyboard/KeyGridView.swift` | `SpaceCursorTests`, `DoubleSpaceTests`, `DeleteRepeatTests`, `TypingUITests` | | Built |
| Accents and symbols from a held key | M4 | `EzraFormatting/HoldMenu.swift`, `EzraFormatting/KeyLayout.swift`, `Keyboard/EzraKeyboard/HoldRowView.swift`, `Keyboard/EzraKeyboard/KeyGridView.swift` | `KeyMenuTests`, `HoldRowTests`, `HoldMenuTests`, `ShiftStateTests`, `HoldRowUITests`; no test has two fingers on the screen, or a touch that iOS takes away | | Built |
| Emoji: groups, the last ones used, skin tones | M4 | `EzraFormatting/EmojiList.swift`, `EzraFormatting/EmojiData.swift`, `EzraFormatting/EmojiMemory.swift`, `Keyboard/EzraKeyboard/EmojiPanelView.swift`, `Keyboard/EzraKeyboard/EmojiGroupBar.swift`, `scripts/update-emoji-list.py` | `EmojiListTests`, `EmojiLayoutTests`, `EmojiMemoryTests`, `KeyLayoutTests`, `EmojiUITests`; no test measures memory, sees an empty box or listens to VoiceOver | | Built |
| Three suggested words: completions, corrections, next words | M4 | `EzraFormatting/WordSuggester.swift`, `EzraFormatting/Vocabulary.swift`, `EzraFormatting/WordContext.swift`, `EzraFormatting/SuggestedWord.swift`, `EzraFormatting/LookupTurn.swift`, `Keyboard/EzraKeyboard/WordLookup.swift`, `Keyboard/EzraKeyboard/WordRow.swift`, `scripts/update-words.py` | `SuggestedWordsWhileTypingTests`, `NextWordTests`, `SuggestedWordEditTests`, `LookupTurnTests`, `SortedLinesTests`, `SuggestedWordsUITests`; no test measures iOS's spelling checker or hears VoiceOver | | Built |
| Shortcuts from the "…" of the clipboard to a page of the app | M4 | `EzraIPC/HandoffLink.swift`, `EzraIPC/KeyboardShortcut.swift`, `Keyboard/EzraKeyboard/ClipboardHead.swift`, `App/EzraApp/Views/RootView.swift` | `HandoffFlagTests`, `DictationUITests`, `ClipboardUITests` | | Built |
| Keyboard test: can the keyboard record by itself, and its memory | M0.5 | `EzraFormatting/KeyboardTestReport.swift`, `EzraIPC/KeyboardShortcut.swift`, `EzraIPC/KeyboardOptions.swift`, `Keyboard/EzraKeyboard/MicrophoneTest.swift`, `Keyboard/EzraKeyboard/KeyboardTestView.swift`, `Keyboard/EzraKeyboard/ClipboardHead.swift`, `App/EzraApp/Views/CustomizeView.swift` | `KeyboardTestReportTests` for the text and the verdict, `KeyboardOptionsTests` and `DictationUITests` for the switch, `scripts/check-boundaries.sh`; nothing here can show what iOS allows | | Built |
| Insert into the right field | M2 | `EzraIPC/DictationClient.swift`, `EzraFormatting/InsertionSpacing.swift` | `DeliveryTests`, `CrashTests`, `CutOffDeliveryTests`, `InsertionSpacingTests`, `SentenceStartTests`, `OneLineTests`, `DictationUITests` | | Built |
| Undo last insertion | M2 | `EzraFormatting/LastInsertion.swift`, `Keyboard/EzraKeyboard/KeyboardViewController.swift` | `LastInsertionTests`, `DictationUITests`, `ClipboardUITests` | | Built |
| Look: one grey surface that ends in iOS's own, lit keys, orange only where something is active | M4 | `Keyboard/EzraKeyboard/SurfaceView.swift`, `Keyboard/EzraKeyboard/KeyGridView.swift`, `Keyboard/EzraKeyboard/RoundButton.swift`, `Keyboard/EzraKeyboard/TopBar.swift`, `EzraFormatting/KeyLayout.swift`, `Design/Palette.swift` | `KeyLayoutTests` for the bottom row and the width of its keys, `DictationUITests` for the size of the buttons, `scripts/check-colors.sh` for every colour; the look is checked by eye | | Built |
| Motion of buttons, keys, the bar above a held key, the emoji, the clipboard and the listening sheet | M4 | `Keyboard/EzraKeyboard/Motion.swift`, `Keyboard/EzraKeyboard/HoldRowView.swift`, `Keyboard/EzraKeyboard/EmojiPanelView.swift`, `Keyboard/EzraKeyboard/ClipboardView.swift`, `Keyboard/EzraKeyboard/KeyboardViewController.swift` | None: no test can see a movement. `DictationUITests`, `EmojiUITests` and `ClipboardUITests` show that the views replace each other | | Built |
| iOS hides its own microphone key | M4 | `Keyboard/EzraKeyboard/KeyboardViewController.swift` | None: the UI tests use a phone on which iOS has no such key | | Built |
| Haptics when the finger lands, a feel for each kind of key and for each step of a held one | M2 | `EzraIPC/KeyboardFeedback.swift`, `EzraFormatting/KeyLanding.swift`, `Keyboard/EzraKeyboard/Haptics.swift` | `KeyboardFeedbackTests` for what is played, `KeyLandingTests` for the order; nothing here can show what is felt | | Built |
| Key clicks that follow the setting in iOS | M2 | `Keyboard/EzraKeyboard/Haptics.swift`, `Keyboard/EzraKeyboard/KeyboardViewController.swift` | None: no test can hear a click | | Built |
| Memory under 30 MB steady, 45 MB peak | M2 | All keyboard code | None possible in the Simulator | | Planned |

## Clipboard

| Feature | Milestone | Code path | Automated test | Device proof | Status |
|---|---|---|---|---|---|
| Cards or a list in place of the keys: a tap types one, its number, the line below, Delete all, what it says without cards | M4 | `Keyboard/EzraKeyboard/ClipboardView.swift`, `Keyboard/EzraKeyboard/ClipboardCell.swift`, `Keyboard/EzraKeyboard/ClipboardHead.swift`, `Keyboard/EzraKeyboard/ClipboardMessage.swift`, `EzraIPC/ClipboardCard.swift`, `EzraFormatting/ClipboardLayout.swift` | `ClipboardCardTests`, `ClipboardLayoutTests`, `KeyLayoutTests`, `KeyboardFeedbackTests`, `ClipboardUITests`, `TypingUITests` without Full Access; no test listens to VoiceOver or measures memory | | Built |
| When the keyboard looks at iOS's clipboard: each second while it is on the screen, not behind the listening sheet, one question at a time. Erasing what is due meanwhile | M4 | `EzraIPC/ClipboardKeeper.swift`, `Keyboard/EzraKeyboard/Pasteboard.swift`, `Keyboard/EzraKeyboard/KeyboardViewController.swift` | `ClipboardKeeperTests`, `ClipboardUITests`; the UI tests answer the question of iOS only if it comes. What the look costs was measured on a Mac only | | Built |
| A copy fits the text around the cursor, and Undo takes it back | M4 | `EzraFormatting/InsertionSpacing.swift`, `EzraFormatting/LastInsertion.swift` | `PastedTextTests`, `LastInsertionTests`, `ClipboardUITests` | | Built |
| History of copied text: what is read, kept and erased | M4 | `EzraIPC/ClipboardClient.swift`, `EzraIPC/ClipboardStore.swift`, `EzraIPC/ClipboardFiles.swift` | `ClipboardClientTests`, `ClipboardStoreTests`, `ClipboardFilesTests`, `scripts/check-boundaries.sh`; nothing here can show the encryption while the iPhone is locked | | Built |
| New copies join by themselves while iOS does not ask, and never in a private field. The clipboard button is filled for a second when one does | M4 | `EzraIPC/ClipboardClient.swift`, `EzraIPC/ClipboardKeeper.swift`, `Keyboard/EzraKeyboard/PrivateField.swift`, `Keyboard/EzraKeyboard/TopBar.swift`, `Keyboard/EzraKeyboard/KeyboardViewController.swift`, `App/EzraApp/KeyboardLink.swift` | `ClipboardClientTests`, `ClipboardKeeperTests`, `KeyboardOptionsTests`, `ClipboardUITests` for two copies in a row. No test sees the filled button. Which fields count as private, and that iOS tells the app about its own copies, only a phone can show | | Built |
| Hold a card to pin, unpin or delete it. Pinned copies are first, without a time, at most 20 | M4 | `EzraIPC/ClipboardStore.swift`, `EzraIPC/ClipboardClient.swift`, `EzraIPC/ClipboardKeeper.swift`, `EzraFormatting/HoldMenu.swift`, `Keyboard/EzraKeyboard/HoldRowView.swift`, `Keyboard/EzraKeyboard/ClipboardView.swift` | `ClipboardStoreTests`, `ClipboardClientTests`, `ClipboardKeeperTests`, `HoldItemTests`, `CardRowTests`, `ClipboardUITests` | | Built |
| Cards or a list, and how long copies stay, chosen in the app | M4 | `EzraIPC/KeyboardOptions.swift`, `EzraIPC/ClipboardHost.swift`, `EzraIPC/ClipboardKeeper.swift`, `EzraFormatting/ClipboardLayout.swift`, `Keyboard/EzraKeyboard/ClipboardView.swift`, `Keyboard/EzraKeyboard/ClipboardCell.swift`, `App/EzraApp/Views/ClipboardSettingsView.swift`, `App/EzraApp/AppServices.swift` | `KeyboardOptionsTests`, `ClipboardHostTests`, `ClipboardFilesTests`, `ClipboardKeeperTests`, `ClipboardLayoutTests`, `ClipboardUITests` for the list. No test taps the time on the page | | Built |
| On, off and Clear all reach the keyboard | M4 | `EzraIPC/KeyboardOptions.swift`, `EzraIPC/Records.swift`, `EzraIPC/HostSession.swift`, `EzraIPC/DictationClient.swift` | `KeyboardOptionsTests`, `SessionStatusTests`, `ClipboardClientTests` | | Built |
| The app switches the history on and off, clears it, and erases what is over its time at each visit | M4 | `EzraIPC/ClipboardHost.swift`, `App/EzraApp/AppServices.swift`, `App/EzraApp/AppSettings.swift`, `App/EzraApp/KeyboardLink.swift`, `App/EzraApp/Views/RootView.swift` | `ClipboardHostTests`, `ClipboardClientTests`; `ClipboardUITests` for the switch, which has to survive a new start of the app. That the app and the keyboard get the same count from iOS, which Clear all needs, only a phone can show | | Built |
| Page with the switch, Clear all, what is kept, and how iOS stops asking. Customize and the keyboard lead to it | M4 | `App/EzraApp/Views/ClipboardSettingsView.swift`, `App/EzraApp/Views/CustomizeView.swift`, `App/EzraApp/Views/RootView.swift`, `EzraSetup/SettingsGuide.swift` | `SettingsGuideTests` for the way through Settings, `HandoffFlagTests` for the link, `ClipboardUITests` for the row and the switch; no test taps Clear all | | Built |

## Text

| Feature | Milestone | Code path | Automated test | Device proof | Status |
|---|---|---|---|---|---|
| Filler words removed, with a switch in the app | M2 | `EzraFormatting/TranscriptFormatter.swift`, `EzraFormatting/FillerRemover.swift`, `App/EzraApp/AppSettings.swift`, `App/EzraApp/DictationController.swift`, `App/EzraApp/Views/CustomizeView.swift` | `TranscriptFormatterTests`, `DictationUITests` | n/a | Proven |
| Colours and haptic strength set in the app | M4 | `EzraIPC/KeyboardOptions.swift`, `App/EzraApp/AppSettings.swift`, `App/EzraApp/Views/CustomizeView.swift` | `KeyboardOptionsTests` | | Built |
| Spoken commands | M2 | `EzraFormatting/SpokenCommands.swift` | `SpokenCommandTests` | n/a | Proven |
| Personal glossary | M2 | `EzraFormatting/Glossary.swift`, `EzraFormatting/GlossaryStore.swift`, `App/EzraApp/GlossaryLibrary.swift`, `App/EzraApp/Views/GlossaryView.swift` | `GlossaryTests`, `GlossaryStoreTests`, `DictationUITests` | n/a | Proven |

## Session and setup

| Feature | Milestone | Code path | Automated test | Device proof | Status |
|---|---|---|---|---|---|
| Sliding timeout of 1 minute by default, 60-minute cap | M3 | `EzraAudio/WarmSession.swift`, `EzraAudio/SessionTimeout.swift`, `App/EzraApp/AppSettings.swift`, `App/EzraApp/SessionController.swift` | `WarmSessionTests`, `SessionTimeoutTests` | | Built |
| Warm recording with capture flag | M3 | `EzraAudio/WarmSource.swift` | `WarmSourceTests` | | Built |
| Live Activity with Stop | M3 | `Widgets/EzraLiveActivity/`, `Widgets/Shared/`, `App/EzraApp/SessionActivity.swift` | `scripts/check-live-activity-binary.sh`, `scripts/check-identity.sh`; no test presses Stop | | Built |
| Interruption or termination ends the session | M3 | `EzraAudio/MicrophoneSource.swift`, `App/EzraApp/SessionController.swift`, `App/EzraApp/AppDelegate.swift` | `WarmSourceTests`, `WarmSessionTests`, `SessionStatusTests`, `InterruptionNoticesTests`, `MicrophonePipeTests` | | Built |
| Home page, setup page and options | M1 | `App/EzraApp/Views/HomeView.swift`, `App/EzraApp/Views/SetupView.swift`, `App/EzraApp/Views/CustomizeView.swift`, `App/EzraApp/AppSettings.swift`, `EzraSetup/SetupFacts.swift` | `GapTests` covers what is missing; `AppUITests` covers the pages, their ends above the tab bar, and a home page and setup page with open steps; `TypingUITests` covers the field in landscape; `DictationUITests` covers the ready state, the session switch, the glossary, the field and the switch for filler words | [2026-12-24](device-runs/2026-12-24-turning-the-phone.md): the keyboard in the field stays when the phone is turned | Built |
| A saved recording on the home page and on the page after the link, thrown away with two taps | M4 | `App/EzraApp/Views/SavedSoundViews.swift`, `App/EzraApp/Views/HandoffOverlayView.swift`, `App/EzraApp/Views/HomeView.swift` | `DictationUITests` for a missing model, a text that waits, the two taps, and X that only hides the page. No test sees the page while a real model works or while iOS prepares one | | Built |
| People who update read once that recordings are saved | M4 | `App/EzraApp/Views/SavedSoundNotice.swift`, `App/EzraApp/Onboarding/Onboarding.swift`, `EzraSetup/SetupFlow.swift` | `SetupFlowTests`, `AppUITests` | n/a | Built |
| App icon | M4 | `App/EzraApp/Assets.xcassets/` | None: the build fails without it, and the look is checked by eye | n/a | Built |
| One set of colours | M4 | `Design/`, `App/EzraApp/EzraTheme.swift`, `Keyboard/EzraKeyboard/Theme.swift`, `Widgets/EzraLiveActivity/LiveActivityTheme.swift` | `scripts/check-colors.sh` for use off the main thread, also of the keyboard's own colours, and for light and dark; `check-boundaries.sh` and `DictationUITests` for a keyboard that is as light as the app in front; looks are checked by eye | [Crashed in build 1](device-runs/2026-12-23-first-run.md); the fix is not yet shown on an iPhone. [As light as the app in front](device-runs/2026-12-24-light-and-dark-keyboard.md) | Built |
| Settings and glossary after a restart | M4 | `App/EzraApp/AppServices.swift`, `App/EzraApp/AppSettings.swift`, `App/EzraApp/GlossaryLibrary.swift` | None: app target only | | Started |
| Onboarding | M4 | `EzraSetup/`, `App/EzraApp/Onboarding/` | `SetupFlowTests`, `PauseTests`, `KeyboardEvidenceTests`, `TryStageTests`, `SettingsGuideTests`; `OnboardingUITests` walks it with the real Settings app of the Simulator | | Built |
| Way to the app's page in Settings | M4 | `App/EzraApp/Settings.bundle/`, `EzraSetup/SettingsGuide.swift` | `SettingsGuideTests` for the words; the Simulator opens the first page of Settings, so nothing shows where the button leads | | Built |

## Accessibility, language and privacy

| Feature | Milestone | Code path | Automated test | Device proof | Status |
|---|---|---|---|---|---|
| VoiceOver labels, hints, actions and announcements | M4 | `Keyboard/EzraKeyboard/KeyGridView.swift`, `Keyboard/EzraKeyboard/HoldRowView.swift`, `Keyboard/EzraKeyboard/ListeningSheetView.swift`, `Keyboard/EzraKeyboard/TopBar.swift`, `App/EzraApp/Views/`, `App/EzraApp/Onboarding/` | `ShiftStateTests` for caps lock; nothing checks the labels as a whole | | Started |
| Dynamic Type | M4 | `Keyboard/EzraKeyboard/Theme.swift`, `App/EzraApp/Views/AdaptiveRow.swift`, `App/EzraApp/Views/HandoffOverlayView.swift`, `App/EzraApp/Onboarding/OnboardingView.swift` | None yet | | Started |
| Reduce Motion | M4 | `Keyboard/EzraKeyboard/Motion.swift`, `Keyboard/EzraKeyboard/WaveformView.swift`, `App/EzraApp/Views/HandoffOverlayView.swift`, `App/EzraApp/Onboarding/` | None yet | | Started |
| Strings ready for translation | M4 | `Localizable.xcstrings` in each target | `scripts/update-strings.sh --check` | n/a | Proven |
| Third-party notices in the app | M4 | `THIRD_PARTY_NOTICES.md`, `App/EzraApp/Views/ThirdPartyNoticesView.swift` | `AppUITests` | | Built |
| No text promises any more that a recording is never in a file | M4 | `App/EzraApp/Info.plist`, `App/EzraApp/Onboarding/PageContent.swift`, `App/EzraApp/Views/CustomizeView.swift`, `docs/PRIVACY.md` | `scripts/check-promises.sh` | n/a | Proven |
| Privacy manifests | M4 | `PrivacyInfo.xcprivacy` in each target | `scripts/check-privacy.sh` | n/a | Proven |

UI tests are in `UITests/`. `scripts/ui-tests.sh` runs them, on GitHub through the `ui-tests` workflow. Package paths are short for the `Sources/` folders of `Packages/EzraKit`, `Packages/EzraWhisperKit` and `Packages/EzraLlama`.
