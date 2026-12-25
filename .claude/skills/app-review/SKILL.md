---
name: app-review
description: Use when preparing a TestFlight or App Store submission, answering an App Review message, or changing something a reviewer checks - background audio, session limits, the Live Activity, the handoff, Full Access, permission texts, network use or privacy. Covers what must stay true and which document to update.
---

# App Review

`docs/APP_REVIEW_NOTES.md` is what the reviewer reads. Every sentence in it must be true of the build that is submitted.

## Promises the code must keep

| Promise | Where it is kept | What proves it |
|---|---|---|
| The keyboard's microphone is on only from a tap to the check mark, X or 5 minutes, and for about two seconds at most after the keyboard has left the screen | `WebMicrophone`, `DictationHost.leave`, `DictationRecorder` | `DictationHostTests`, and an iPhone |
| The page that records loads nothing and reaches no address | `WebMicrophone` | `check-boundaries.sh` |
| The keyboard opens nothing for a dictation | `EzraFeatureFlags`, `HostLauncher` | `HandoffFlagTests`, `DictationHostTests`, `check-boundaries.sh` |
| The keyboard test listens only after a tap on Test, and stores and logs nothing | `MicrophoneTest`, `KeyboardShortcut` | `check-boundaries.sh`, `KeyboardOptionsTests` |
| Older way only: a session ends after the timeout, and after 60 minutes at the latest | `SessionPolicy`, `WarmSession` | `WarmSessionTests` |
| Older way only: outside a dictation only 0.4 seconds of audio are kept, in memory | `WarmSource` | `WarmSourceTests` |
| The recording of a dictation is in a protected file in the own container of whoever records, in no backup and in no log. It goes once its text is ready, and otherwise after one day, when the keyboard next appears | `SoundFolder`, `SoundDecision`, `HostSession.cleanUp` | `SavedSoundTests`, `SoundDecisionTests`, `SavedDictationTests`, `check-boundaries.sh`; `check-promises.sh` for the texts, and an iPhone for the lock |
| Older way only: Stop turns the microphone off at once | `StopSessionIntent`, `WarmSession.end` | `WarmSessionTests`, and an iPhone |
| The Live Activity carries no words | `SessionAttributes` | `check-boundaries.sh` |
| Live words are only shown and never inserted, and they leave the disk when the recording ends | `Drafts`, `HostSession.save`, `DictationClient` | `DraftTests`, `LiveWordsTests`, `DictationUITests` |
| Older way only: the live words test keeps numbers and no words: a list in memory, and the last dictation in a file | `LiveWordsTest`, `DraftReport`, `DictationCost` | `DraftReportTests`, `DictationCostTests`, `DictationUITests` |
| Clipboard history is off until turned on, every text about it says that passwords without a mark are kept, and the app never opens a copy. Nothing joins by itself while iOS may ask, and a filled button shows each copy that does | `ClipboardOptions`, `ClipboardClient`, `ClipboardKeeper`, `TopBar.showJoin`, `ClipboardSettingsView` | `ClipboardClientTests`, `ClipboardKeeperTests`, `ClipboardUITests`, `check-boundaries.sh`; read the page, `PRIVACY.md` and the notes for the texts |
| Only the model downloader uses the network | `ModelDownloader` | `check-boundaries.sh` |
| The background mode is `audio` and nothing else | `App/EzraApp/Info.plist` | `check-live-activity-binary.sh` |
| No tracking, no collected data, and every required-reason API is declared | `PrivacyInfo.xcprivacy` in each target | `check-privacy.sh` |
| QWERTY works without Full Access | `KeyGridView` | `TypingUITests` |

## When you change one of them

1. Change the notes in the same pull request: the text for the reviewer, the test steps and the table of guidelines.
2. Change `docs/PRIVACY.md` if it concerns data, and the text the user sees: `NSMicrophoneUsageDescription`, the Settings footers, the keyboard messages.
3. Do not add a background mode, an entitlement or a network request without a maintainer's approval.

## Before a submission

1. Read the current guidelines. Section numbers and wording change, so do not rely on memory or on our notes.
2. Read "The risk in the hidden page" in the notes with a maintainer. The way the keyboard records is the most likely question of a reviewer.
3. Work through `docs/RELEASE_CHECKLIST.md` on a physical iPhone, with the `device-proof` skill.
4. Submitting is a maintainer's decision. Prepare it, and stop there.

## After a rejection

1. Quote the guideline and the reviewer's words exactly. Do not guess what they meant; ask in the Resolution Center if it is unclear.
2. If it is about the hidden page, a maintainer decides about `EzraFeatureFlags.dictatesInKeyboard`. Turning it off brings back the older way, with its own notes and its own risk.
3. If it is about recording, answer with the tap, the indicator, the listening view and test steps 5 to 7. Never hide or shorten what the microphone does.
4. Record the outcome in section 11 of `ARCHITECTURE_AND_PLAN.md`.
