# Ezra architecture and plan

Ezra is an offline dictation keyboard for iOS that runs Whisper on the phone. This document records the design, the evidence behind it and the decisions taken.

- **Status:** the keyboard records and writes a dictation by itself (sections 5.9 and 6.4). The way through the app, which milestones M1 to M3 describe, is still in the code and switched off.
- **Last updated:** 25 December 2026.
- **Related:** [UX](docs/UX_AND_QOL.md), [milestones](docs/MILESTONES.md), [feature map](docs/FEATURE_MAP.md).

Statements marked **(unproven)** need a physical iPhone. Milestone M0.5 tests them before we build on them.

## 1. Summary

The keyboard does a whole dictation alone: it records, turns the sound into text and types it. The app does not have to run, and it may have been closed by the user. It is there for everything that is not a dictation: the setup, the models, the settings, the glossary, and what was learned.

| Process | Owns | Must never |
|---|---|---|
| Keyboard (`EzraKeyboard`) | UIKit interface, haptics, text insertion. During a dictation also the microphone, the recording and the speech model | Use the network, record without a tap, or open the app for a dictation |
| Host app (`EzraApp`) | Downloads, models, settings, the glossary, the page with what was learned | Insert text or assume the keyboard is running |

They exchange small files in an App Group container. Darwin notifications only say "look at the files again".

iOS stands in the way twice, and each time there is one way around it:

- **The microphone.** iOS gives none to a keyboard. It gives one to a web page inside the keyboard, because WebKit records in a process of its own. So a hidden page records and passes the sound on (`WebMicrophone`). It uses public interfaces only, loads nothing, and may not reach any address.
- **The memory.** iOS ends a keyboard that uses more than about 77 MB. `EzraWhisper` runs the model on the Neural Engine, whose memory does not count, and stays below that ([measured](docs/device-runs/2026-12-25-whisper-in-the-keyboard.md), section 7.6).

**What can end this:** Apple describes the web page's microphone, but not its use in a keyboard. A new version of iOS or a reviewer can object. So the way of the earlier builds is still in the code and tested. `EzraFeatureFlags.dictatesInKeyboard` switches between the two:

1. **Warm session.** The app keeps the microphone on for a while, and the keyboard dictates through it (section 6.1).
2. **Handoff.** Without a session the keyboard opens the app, which starts recording, and the user swipes back (section 6.2).

Whether a keyboard with Full Access can record through `AVAudioEngine` is asked by a hidden [keyboard test](docs/UX_AND_QOL.md#keyboard-test). Dictation does not use it.

## 2. Requirements

| # | Requirement | Where it is met |
|---|---|---|
| R1 | Open-source iOS keyboard in Swift | Sections 4 and 8 |
| R2 | Whisper runs on the phone and is stored there | Section 7 |
| R3 | Works offline after setup | Section 7.3 |
| R4 | Good for AI prompts and for general dictation | [UX: formatting](docs/UX_AND_QOL.md#formatting) |
| R5 | Clear haptics | [UX: haptics](docs/UX_AND_QOL.md#haptics) |
| R6 | iPhone 12 is the oldest phone we design and test for | Section 7.1 |
| R7 | iOS 18.0 or later | Section 4 |
| R8 | Rename by editing one file | Section 4.3 |
| R9 | Anyone can build and test without an Apple account | Sections 4.4 and 9 |
| R10 | The speech engine can be replaced | Section 7.5 |

An Android version is out of scope. Keeping the formatter and engine protocol free of UIKit and WhisperKit types leaves that option open at no cost.

## 3. Evidence that shaped the design

### 3.1 Platform rules

| Finding | Effect on Ezra | Source |
|---|---|---|
| iOS 27 blocks the Neural Engine in the background unless the app has `com.apple.developer.background-tasks.continued-processing.inference`. It also counts Neural Engine memory against the app. | The keyboard is on the screen while it writes, so it needs no entitlement. The app needs it for a warm session. On an iPhone 12 Pro Max with iOS 27.3.1 the memory of the Neural Engine did not count for the keyboard ([measured](docs/device-runs/2026-12-25-whisper-in-the-keyboard.md)). | [iOS 27 release notes](https://developer.apple.com/documentation/ios-ipados-release-notes/ios-ipados-27-release-notes), [entitlement](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.background-tasks.continued-processing.inference) |
| One developer reports that adding the entitlement restored background Whisper on iOS 27. Another measured background Neural Engine work at close to foreground speed while recording. | The design is plausible but **(unproven)** on an iPhone 12. | [whisper.cpp #3914](https://github.com/ggml-org/whisper.cpp/issues/3914), [Liner Notes](https://linernotes.aves.ltd/en/blog/background-neural-engine/) |
| An app cannot start the microphone from the background, but can continue a recording started in the foreground. | The session starts in the foreground, and the microphone runs until it ends. | [Ara](https://github.com/sebastiendb/Ara) |
| Guideline 4.4.1: keyboards must work without Full Access, must offer the next keyboard, and must not "launch other apps besides Settings". | QWERTY is required, not optional. The keyboard does not open the app. The handoff would, so it sits behind a flag that is off. | [App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/) |
| Guideline 2.5.4 limits background modes to their purpose, and 2.5.14 requires a clear sign of recording. | The keyboard records only after a tap and while it is on the screen, and shows that it listens. A session has a Live Activity and a time limit. | [App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/) |
| Since iOS 26.4, apps can no longer return the user to the previous app automatically. | Ezra teaches the swipe back. Reports differ on whether iOS shows a back arrow. | [Superwhisper](https://superwhisper.com/docs/common-issues/ios-26-keyboard-changes), [KeyboardKit](https://keyboardkit.com/blog/2026/03/02/ios-26-4-host-application-bundle-id-bug) |
| Opening URLs from a keyboard needs Full Access on iOS 26 and later. | The handoff is offered only with Full Access. | [KeyboardKit](https://docs.keyboardkit.com/documentation/keyboardkit/navigation-article/) |
| A keyboard without Full Access can only read the App Group. | It cannot send commands, keep a recording that outlives it or read iOS's clipboard, so dictation needs Full Access. | [Apple](https://developer.apple.com/documentation/uikit/configuring-open-access-for-a-custom-keyboard) |
| The keyboard memory limit is not published. Reports range from about 30 to 90 MB, and an iPhone 12 Pro Max gives 77 MB. | The budgets in section 7.4. | [KeyboardKit](https://docs.keyboardkit.com/documentation/keyboardkit/developer-memory-management/), [Hex](https://github.com/anomalyco/hex/blob/dev/ios/docs/dictation.md) |
| iOS mutes haptics during recording unless the recording app allows them. | The host calls `setAllowHapticsAndSystemSoundsDuringRecording(true)`. Its effect on another process is **(unproven)**. | `AVAudioSession.h`, iOS 27.2 SDK |

### 3.2 WhisperKit facts (version 1.2.0)

- `download: false` stops model downloads only. If `tokenizer.json` is missing or fails to load, WhisperKit downloads it from Hugging Face. The published model folders do not contain it. Section 7.3 closes this gap.
- The package builds in Swift 5 language mode, and its main class is not `Sendable`.
- By default it uses the CPU for audio features and the CPU with the Neural Engine for the rest. It does not use the GPU on iOS 17 or later, which is what background work needs.
- Prompt tokens have caused empty results in the past, and [one such bug is open](https://github.com/argmaxinc/argmax-oss-swift/issues/525).

### 3.3 Speed and accuracy

Published Argmax measurements, collected by [Obelisk](https://obelisk.club/models/whisper). Speed is seconds of audio per second of processing. WER is word error rate on LibriSpeech; lower is better.

| Device | Model | WER | Speed |
|---|---|---|---|
| iPhone 12 mini | `small` | 9.7% | 5.3x |
| iPhone 13 | `large-v3` compressed, 626 MB | 6.9% | 4x |
| iPhone 15 | `large-v3` compressed, 626 MB | 6.8% | 3.5x |
| iPhone 16 | `large-v3` compressed, 626 MB | 6.8% | 7.2x |
| iPhone 17 Pro | `base` | 16.5% | 60.6x |
| iPhone 17 Pro | `small` | 9.9% | 20.6x |

At 5.3x, two minutes of speech would leave about 23 seconds of waiting on an iPhone 12. The host therefore transcribes during recording (section 6.1).

### 3.4 Memory during the first load

The first time Core ML loads a model for the Neural Engine, it prepares the model for that chip. This can use far more memory than normal use:

- A 0.6 GB speech model reached about [2.4 GB and was killed on a 4 GB iPhone 11](https://arturberkovics.com/blog/ios-neural-engine-model-load-memory-crash/).
- A [separate test](https://github.com/voiceping-ai/ios-mac-offline-transcribe) saw WhisperKit `base` and larger run out of memory on a 4 GB iPad.
- iOS kills the process, so no error handler runs. An app that loads at launch can crash in a loop.
- The prepared model is cached. An iOS update clears the cache, so the peak returns. So does an update of the app: on an iPhone 12 Pro Max, the first load of `small.en` after an install took 60 seconds, and the next ones 1.3.
- What was prepared before an update of the app is never read again, and iOS deletes it only when the phone runs out of storage. For `small.en` it is about 560 MB. So the first launch after an update deletes it (`PreparedModels`).

We found no published figures for Whisper `small` on an iPhone 12.

## 4. Project structure

### 4.1 Targets

| Target | Kind | Added in | Links |
|---|---|---|---|
| `EzraApp` | App, SwiftUI | M0 | All packages |
| `EzraKeyboard` | Keyboard extension, UIKit only | M0 | `EzraIPC`, `EzraFormatting`, `EzraAudio`, `EzraDictation`, `EzraWhisper` |
| `EzraLiveActivity` | WidgetKit extension | M3 | No package. It compiles `Widgets/Shared` together with the app, and the colours in `Design` like every target. |

The Stop button of the Live Activity uses `LiveActivityIntent`, which runs in the host process. The extension therefore needs no IPC and has no App Group entitlement.

### 4.2 Packages

```
ezra/
├── Config/
│   ├── AppIdentity.xcconfig       names, bundle IDs, App Group, URL scheme
│   └── LocalSigning.xcconfig      git-ignored, optional
├── project.yml                    XcodeGen input; .xcodeproj is never committed
├── Design/                        the colours, compiled into all three targets
├── App/EzraApp/
├── Keyboard/EzraKeyboard/
├── Widgets/
│   ├── EzraLiveActivity/          what the Live Activity looks like
│   └── Shared/                    its attributes and Stop intent, also compiled into the app
├── Packages/
│   ├── EzraKit/                   no third-party dependencies
│   │   ├── EzraIPC                contract, file store, both sides' decisions, identity reader, feature flags
│   │   ├── EzraFormatting         formatter, commands, glossary, insertion and undo planning, key layouts, suggested and learned words
│   │   ├── EzraAudio              microphone, warm session and its limits, saved recordings, conversion, splitting at pauses
│   │   ├── EzraDictation          one dictation from sound to text: chunks, live words, their cost; the host in the keyboard; knows no engine
│   │   ├── EzraInference          SpeechEngine, models (catalogue, download, storage), load guard, fake engine
│   │   ├── EzraSetup              pages of the first launch, what is still missing, the way through Settings
│   │   └── EzraMemory             what was learned, for the app: learns from dictations, shows and changes the rest
│   ├── EzraWhisper/               Whisper with little memory, for the keyboard. No dependencies
│   └── EzraWhisperKit/            depends on EzraKit and WhisperKit 1.2.0
├── scripts/
└── docs/
```

`EzraKit` declares no external packages, so nothing in it can bring WhisperKit into the keyboard. Only `EzraWhisperKit` imports that. The keyboard may not link `EzraInference` either: it needs neither the catalogue nor the downloader, which uses the network. One file each in the keyboard knows WebKit (`WebMicrophone.swift`) and `EzraWhisper` (`SpeechModel.swift`), and `OwnDictation.swift` joins them. Tests for `EzraKit` run on a Mac with `swift test`, without a Simulator.

Because `.xcodeproj` is not committed, neither is its `Package.resolved`. External packages are therefore pinned with `exact:`.

### 4.3 Identity in one file

```
// Config/AppIdentity.xcconfig
APP_DISPLAY_NAME = Ezra
KEYBOARD_DISPLAY_NAME = Ezra
APP_BUNDLE_ID_BASE = io.github.delwoa.ezra
APP_URL_SCHEME = ezra

APP_BUNDLE_ID = $(APP_BUNDLE_ID_BASE)
KEYBOARD_BUNDLE_ID = $(APP_BUNDLE_ID_BASE).keyboard
LIVE_ACTIVITY_BUNDLE_ID = $(APP_BUNDLE_ID_BASE).liveactivity
APP_GROUP_ID = group.$(APP_BUNDLE_ID_BASE)

#include? "LocalSigning.xcconfig"
```

- Info.plist and entitlement files refer to these settings. Swift reads the values from Info.plist through one type in `EzraIPC`.
- Product and module names stay fixed. Only the display name changes in a rename, so a name with a space cannot break the build.
- Markdown files may mention these values. Source, project and script files may not.
- Changing the bundle ID or App Group after release creates a new app, and users' data does not move. Choose the final values before the first public build.

### 4.4 Signing

No team ID is committed. Simulator builds and CI use `CODE_SIGNING_ALLOWED=NO`. For a physical iPhone, a contributor creates `Config/LocalSigning.xcconfig` with their team ID and their own bundle ID base. The include comes last, so its values win.

## 5. IPC contract

**Who is the host?** Sections 5.2 to 5.6 speak of a keyboard and a host. The host is whoever records and writes. With `dictatesInKeyboard`, that is a part of the keyboard itself, and section 5.9 says what is different then. The contract is the same, because the problem is the same: iOS can end a keyboard between any two lines, and it can keep one keyboard process for each app. The next one has to find what the last one left undone.

### 5.1 Rules

1. Each file has one writer. Only the writer changes or deletes it. Copies in `clipboard/` are the exception for deleting: the keyboard writes each one once and never changes it. It can only move one to the pinned copies and back. A copied picture is a folder with two files, and it counts as one file here: it gets its name when it is complete, and moves and goes as a whole. Once the time of a copy that is not pinned is over, or once its generation is retired, it has no writer any more, and either process may delete it. What was learned is the other exception: the app makes and deletes the folder of a generation, with the keyboard's file in it.
2. Files describe the wanted or current state, not events. Reading one twice does no harm.
3. Writes are atomic: write a temporary file, then rename it. `meter.bin` is the exception.
4. Every JSON file has a version, `v`. A reader ignores versions it does not know. The version stays the same when an optional field is added, or when a field is removed that no current reader needs, because decoding skips fields it does not know.
5. A Darwin notification means "read the files again". It carries no data and may be lost.
6. No file locks and no SQLite in the App Group. iOS can kill an app that is suspended while holding a lock there.

### 5.2 Files

```
<App Group>/ipc/
  intent.json              keyboard
  receipts/<id>.json       keyboard
  keyboard-seen.json       keyboard
  status.json              host. In the App Group always the app
  .status.tmp              host, the next status while it is being written
  results/<id>.json        host
  meter.bin                host
```

| File | Fields |
|---|---|
| `intent.json` | `v`, `requestId` (UUID), `seq`, `desired` (`record`, `finish`, `cancel`), `createdAt`, `expiresAt` |
| `receipts/<id>.json` | `v`, `requestId`, `claimedAt`, `deliveredAt` (optional), `mayLearn` (optional) |
| `keyboard-seen.json` | `v`, `lastSeenAt` |
| `status.json` | `v`, `hostLaunchId`, `updatedAt`, `requestId`, `ackedSeq`, `phase`, `recordingStartedAt` (optional), `setup`, `canRecord` (optional), `sessionExpiresAt` (optional), `hapticsEnabled`, `hapticStrength` (optional), `showsKeyboardTest` (optional), `splitsKeys` (optional), `hasGraphiteKeys` (optional), `hasSmartPunctuation` (optional), `error`, `words` (optional), `wasCutOff` (optional), `savesSound` (optional), `savedUntil` (optional), `ownCopy` (optional), `clipboard` (optional): `isOn`, `generation`, `cleared`, `layout`, `hoursKept`, `revision` (the last four optional), `memory` (optional): `isOn`, `fromTyping`, `fromDictation`, `generation`, `revision`, `dictation` (optional): `model`, `removesFillers`, `showsWords` |
| `results/<id>.json` | `v`, `requestId`, `text`, `completedAt`, `keepUntil` (optional) |
| `meter.bin` | One 32-bit level, overwritten in place about 10 times a second while recording. A torn read shows one wrong frame. The file's modification time is the host's sign of life, see below. |

Two classes hold the decisions: `HostSession` for the host and `DictationClient` for the keyboard. The app and the keyboard only carry out what they return. Small types beside them decide what the user sees and feels: `KeyboardNotice` which message stands above the keys, `KeyboardFeedback` what the finger feels, and `StoppedSheet` which case the sheet of a stopped dictation shows, which buttons it has and what a tap on each does.

**The sign of life is `meter.bin`.** The host writes the loudness on the task that records, right after the piece of sound is in its file, and never on the main actor. So a new date on this file means that the last piece is safe, however busy the host is. The keyboard looks every 0.2 seconds while the intent says `record` and the phase is `recording` (`LastSound`):

| Since the last loudness | The keyboard |
|---|---|
| 0.7 seconds | The bars fall flat, the clock stands, and one probe goes out. Nothing is said yet: most gaps end here |
| 1.5 seconds | The state is `stopped`. The keyboard raises its alarm and shows the sheet |
| It comes back | The state is `recording` again, with the true time. Nothing was lost |

- A piece of sound comes every 85 to 100 milliseconds, so 15 are missing at 1.5 seconds. The longest gap in [five minutes on an iPhone 12 Pro Max](docs/device-runs/2026-12-25-five-minutes.md) was 0.12 seconds.
- The file does not name a request. A loudness from before `recordingStartedAt` is of another dictation, and the start counts instead.
- **A date in the future proves nothing,** and neither does a file that is not there. Then the probe and 3.5 seconds decide, as for a host that transcribes. A clock that is set back in the middle of a dictation is right again with the next loudness. One that is set forward looks like a pause, because the last loudness is old then. The keyboard can raise a false alarm for one look, and the next loudness takes it back.
- In the last second before the 5-minute limit the probe decides too, because the host ends the recording there by itself.
- After the tick the loudness has to stop, so it counts no more.

`hapticStrength`, `showsKeyboardTest`, `splitsKeys`, `hasGraphiteKeys` and `hasSmartPunctuation` are choices made in the app. They are optional, so an older file still counts, and an app that is older than the keyboard simply does not send them. A status without `splitsKeys` means on: with the phone on its side, the keys stand in two halves. One without `hasGraphiteKeys` means off: the keys are flat. One without `hasSmartPunctuation` means on: quotes are curly, and two hyphens become a dash. The keyboard also remembers these three in its own storage. It lays out its keys before it has read a file, and without Full Access it reads none, so it does as the app said last. No file is no choice, and changes nothing. `clipboard` is a choice too. Nil means that the app has not said anything, and that is not the same as off: see section 5.7. The host keeps the last value it knows when the app passes nil. In `clipboard`, `layout` is `cards` or `list`, and `hoursKept` is 1, 24 or 168. If one of them is missing, or holds something that only a later build knows, it counts as cards and 24 hours. `revision` goes up when the user changes one of them, because the generation stays the same then, and somebody has to tell which of two choices is the newer one. `cleared` is the generation that began with the last Clear all, and the switch keeps it. Nil means that the user has never cleared the history in the app, or that the app is older and does not send it.

`ownCopy` is another number after each copy that the app itself has made: the time in milliseconds, or one more than the last number if that is higher. Nil means that it has made none. The keyboard needs it to know what a quick read proves: see section 5.7. It says nothing about the copy, and the keyboard only looks whether it has changed. **It is not iOS's count, and no count of the app may be compared with one of the keyboard.** On an iPhone, the same copy had another count in the app than in the keyboard. In the Simulator the two are equal, so only an iPhone shows a mistake here ([measured](docs/device-runs/2026-12-24-clipboard-counts.md)).

`memory` is what the app says about learning, see section 5.8. Nil means that it has not said anything: the keyboard then uses nothing, learns nothing and deletes nothing. The host keeps the last value it knows when the app passes nil. A switch that is missing, or that holds something only a later build knows, counts as off.

`mayLearn` in a receipt says whether the app may count the words of this text. The keyboard asks its field right before the text goes in, because an app can send it at once and show another field. Only `true` is a yes: nil comes from a private field, from one that wants no suggested words, and from a keyboard of an older build.

`dictation` is what the keyboard needs to write a dictation itself: the folder of the model below `models/`, and the choices for filler words and live words. Nil means that the app has no model that the keyboard can use, or has not said so yet. Then the keyboard says that a model is missing.

`words` is the text of a dictation while it is being recorded, for the listening sheet only. Nobody ever inserts it, and no other file keeps it.

- **Nil** means that this dictation has no words to show, or no more of them. An empty text means that there will be words, but none was heard yet. The host decides between the two in the write that says `preparing`, so the sheet knows its layout from the start. Nil is final: after it, the request gets no more words.
- **It exists only while the phase is `preparing` or `recording`.** `HostSession.save` is the only place that writes the status, and it removes the words in any other phase. So the write that ends a recording is also the one that removes them.
- **It holds at most the last 2,000 characters.** The sheet shows less than that and cannot scroll back.
- **The listening sheet shows it only for its own request, and only while the host lives:** the loudness says so, or, where that proves nothing, a status that is less than 3.5 seconds old by the host's own time. After the tick the keyboard goes on showing the last words that it read itself, until the text arrives. It forgets them when it leaves the screen and with every new request.
- **The sheet of a stopped dictation shows the last words too.** They say what was heard until then, also when nothing is saved. A keyboard that opens later finds them in the file until the next launch of the host, whose first write removes them, and for a day at most.

`wasCutOff` says that the recording ended before the user stopped it: a call, Siri, a headset, or a microphone that went silent (section 6.1). Its text is written all the same. It is also set if the loudness had stopped 1.5 seconds or more before the end, as with a muted headset: the keyboard has said then that the recording stopped, so its text has to wait for the user like that of any other cut. The end is the time of the user's `finish`, or, if there is none, the moment when the host ends the recording itself: at the 5-minute limit, by Stop, or with the session. The host sets it in the write that says `transcribing`, and also for a recording whose host died before the user stopped it, or that the iPhone had no room to save completely. `HostSession.save` removes it in every phase but `transcribing`, `ready`, and `failed` with a saved recording. Nil means no, also from an older host. The keyboard uses it for the sheet that says so, for "Recording stopped early" where nobody saw that sheet, and to offer "Get the text" if the host stops answering before the text is there.

`savesSound` says whether the recording of this request is in a file that outlives the host. True means all of it so far, false only the beginning, because the iPhone was full, and nil nothing. The host writes it with `recording`, once the first piece is in the file. It removes it in `idle`, `cancelled` and `ready`, and when the recording is gone. A new process of the host believes the file and not this field. The keyboard offers "Get the text" for a request that failed, or whose host is silent, if `savesSound` is not nil. It says "Your recording is saved" only if it is true.

`savedUntil` is the moment from which on the iPhone had no room for more of the recording. It is there only with `savesSound` false. The keyboard says with it how many seconds are saved and how many are missing. Nil means that nobody knows, also from an older host, and the keyboard then names no number.

`keepUntil` is in the result of a recording that was cut off, of one whose text was written from the saved recording, and of any text that comes 3.5 seconds or more after the last word. That is how long the keyboard waits for a silent host, so it may have said that the dictation is saved: iOS often only pauses the host, which then finishes from memory. A call can last longer than the 10 minutes that a text is kept otherwise, and the keyboard is not on the screen meanwhile. Nil means 10 minutes after `completedAt`. With a date:

- **The text is kept until then, one day after the last word.** That is the date of the recording's file, also if the host notices the end hours later. Without a file, it is the moment when the host starts to write the text. The recording and its text share this one day. It gets 10 minutes in any case, because iOS can pause the host for a day before it writes the text. It is never kept longer than a day after `completedAt`, whatever the file says (`ResultRecord.isExpired`).
- **It goes in by itself only within 10 minutes of the user's last step** (`createdAt` of the intent), and as always only into the first field. After that it is offered, also in the first field, because the user has done something else since.
- **The microphone does not replace it, and never types it.** A tap opens the sheet, which says that nothing is recorded yet and shows how the text begins. The text may belong in another chat or be in the field already, so the user chooses: Insert, Later or Throw away. Only after that the microphone starts a new dictation. A text without `keepUntil` is replaced by the first tap.
- **The host deletes it as soon as nobody can insert it any more:** the intent names another request, or says `cancel`. A result without `keepUntil` simply expires.

The status is written through one fixed name, `.status.tmp`, because it can hold words. Whatever a crash leaves there, the next write replaces, and each launch of the host begins with a write.

The host marks the folder `ipc/` as left out of backups, where a copy of a text would outlive every rule of section 5.6. Apple calls this mark guidance, and not a guarantee.

`glossary.json` is in the App Group too, next to this folder and not in it. Only the host reads or writes it, because replacement runs in the host after transcription. It has its own version number: the words were typed by the user, and an update of the IPC files must not lose them. The keyboard never loads it, and `check-boundaries.sh` enforces that.

**The clipboard history** has a folder of its own beside `ipc/`, because the files in `ipc/` may be ignored after an update, and what the user copied may not.

```
<App Group>/clipboard/<generation>/recent/<time>-<UUID>.txt     keyboard, one copy
<App Group>/clipboard/<generation>/pinned/<time>-<UUID>.txt     keyboard, one copy that stays
<App Group>/clipboard/<generation>/recent/<time>-<UUID>.image/  keyboard, one picture, also in pinned/
    original.<type>                                             its bytes as they were copied, such as original.public.heic
    small                                                       at most 400 pixels long, for the card. JPEG or PNG
<App Group>/clipboard/<generation>/recent/.<UUID>/              a picture that is being deleted, also one from pinned/
<App Group>/clipboard/.<UUID>/                                  a retired generation that is being deleted
<keyboard's own folder>/clipboard/state.json                    keyboard, holds nothing that was copied
```

| Part | Meaning |
|---|---|
| A copy | Plain UTF-8 text, or a folder with a picture. It is written under a hidden name, `.<name>.tmp`, and then renamed, so a reader sees all of it or nothing. It never changes after that |
| `<time>` | Milliseconds since 1970, when the copy was added, or when it was pinned or unpinned. It comes first in every name, so whoever erases reads names only |
| `<UUID>` | The copy itself. It stays the same when the copy is pinned or unpinned, so a card on the screen keeps its name |
| `pinned/` | Made with the first pin. No sweep looks into it |
| The end of the name | The kind, which is also the version. A new format gets a new ending. A build that does not know it does not show the file, and still erases it on time. `.image` came with the pictures: the builds before it deal with such a folder like this |
| `<generation>` | Also a time and a UUID. The app starts a new one each time the user switches the history on or off or clears it, and that retires every older one. A new generation is always later than the last one, also after the clock was set back |
| `state.json` | `generation`: the newest one that a keyboard has followed. `change`: the count of the last copy that was dealt with. `isDone`: whether Ezra has finished with it. `name`: the file that was meant for it. `freedBy`: the count of the copy whose read has shown that iOS does not ask. Nil if iOS may ask, and in a file from an older build. `ownCopy`: what the app had said about its own copies when that copy was dealt with. `wasClearedInApp`: whether Clear all in the app has come after that copy |

The folder of a generation and the folder of `state.json` are left out of backups. The copies and `state.json` are written with complete file protection.

**What was learned** has a folder of its own too, for the same reason:

```
<App Group>/memory/<generation>/typed.txt     keyboard, counts of what was typed on its keys
<App Group>/memory/<generation>/spoken.txt    host, counts of what was dictated. Not the app, but the keyboard, if it dictates itself
<App Group>/memory/<generation>/yours.json    host, what the user has changed, added and wants forgotten
<App Group>/memory/<generation>/.<file>.<UUID>.tmp    a file that is being written
<App Group>/memory/.<UUID>/                   a retired generation that is being deleted
```

Both folders are left out of backups, and the files have complete file protection. What is in them is in section 5.8.

**The saved recording** is in the host's own container, where the keyboard cannot look. It exists so that a dictation outlives the host.

```
<host's container>/Library/Application Support/Recordings/<requestId>.pcm      host, 16 kHz, mono, 16 bit
<host's container>/Library/Application Support/Recordings/<requestId>.tried    host, empty
```

- **What:** one dictation with the 0.4 seconds before the tap, 1.9 MB a minute. It has no header, because a header is wrong after a crash. Half a sample at the end is left out.
- **How:** `SoundWriter` appends each piece on the task that records, before the piece is transcribed or its loudness is written. The audio tap and the main actor never touch the disk. There is no `fsync`: what was written outlives the process, and only an iPhone that switches off can lose the last seconds.
- **Protection:** the folder and each file have `completeUnlessOpen`. The host can go on writing to an open file while the iPhone is locked. Once the file is closed, nobody can read it until the unlock. The folder is left out of backups. If iOS refuses one of the two, nothing is saved.
- **Full disk:** the dictation goes on in memory. If the first piece does not fit, there is no file. If a later one does not, the file keeps the beginning and gets nothing more, because a recording with a hole in it says something else.
- **`.tried`** is written before the text is, and deleted after every outcome. If it is still there, writing the text may have ended the host, and the host does not try again by itself.

`SoundDecision.decide` is the only place that says what happens to a recording. `HostSession` asks it at each launch, when the app comes to the screen, when iOS opens the files after a restart, for each intent, and when a run fails or was cancelled. The first row that fits counts:

| What is found | What the host does |
|---|---|
| This process records it, or writes its text | Nothing. That run ends it |
| The intent, the result or the receipt cannot be read | Nothing. It decides again when the files can be read |
| The user threw it away in the app (`cancelled` in the status) | Deletes the recording, then the result |
| The intent says `cancel`, or names another request | The same |
| A receipt | Deletes the recording, then the result if the receipt is complete |
| A result without a receipt, and the day is not over | Sets `keepUntil`, then deletes the recording. It never writes the text twice |
| The last piece is older than a day | Deletes the recording. A result expires by itself |
| No sound in it | Deletes it, and says "No speech heard" |
| No intent | Nothing until its day is over. No keyboard waits for the text |
| `.tried` | Nothing by itself. "Get the text" starts it |
| Anything else | Writes the text, once the app is on the screen or the user asks for it |

Three rules hold everywhere:

- **"Cannot be read" is not "damaged".** Before the first unlock after a restart, every file is closed. A damaged intent or result counts as missing. A damaged receipt counts as a receipt, because a keyboard was there.
- **A result never goes before its recording.** Without the result, the receipt would go next, and the host would write the same text again.
- **Every failure keeps the recording.** Only its text, "no speech", the user and its age delete it. The date of a file that comes from the future is set to now, so its day begins now.

**The model for the keyboard** is in the App Group:

```
<App Group>/models/<model>/        app, the chosen model
<App Group>/models/.unfinished/    app, a copy that is being made
```

The app keeps its models in its own container and copies the chosen one here (`KeyboardModels`). On the iPhone's file system a copy takes no space of its own. It gets its name when it is complete, so the keyboard sees all of it or nothing. Then the app deletes the one before, and then it names the new one in `status.json`. In the moment between the two, the keyboard finds no model. It says so, or keeps the recording and writes its text when the new one is there. If the app dies in between, its next launch goes on from there. Core ML prepares the model for each process on its own and keeps the result in the process's own container. It does that again after each installation, which takes about a minute.

### 5.3 Requests

`phase` moves through:

```
idle -> preparing -> recording -> transcribing -> ready
            |            |             |
            +------------+-------------+--> failed(error) or cancelled
                                       ^          |
                                       +----------+  "Get the text", if the recording is saved
```

Four things end a recording and lead to `transcribing`: `finish`, the 5-minute limit, the end of the session by its time or by Stop, and a cut (`wasCutOff`). Only a cut in the first moment fails, with `interrupted`: below 0.7 seconds of sound, 0.4 of which are from before the tap, there is no word in it.

- **Start:** the keyboard writes a new `requestId` with `desired: record` and posts a notification.
- **Acknowledge:** the host writes `status.json` with that `requestId` and `ackedSeq`. If the keyboard sees no acknowledgement within 400 ms, it treats the host as gone and sends the same request again as a handoff. Only a phone can show whether 400 ms is right **(unproven)**.
- **Late host:** the host ignores a `record` intent after `expiresAt`, so it can never start recording long after the tap. `expiresAt` is 2 seconds for a warm request and 60 seconds for a handoff.
- **Quick stop:** `finish` can replace `record` before the host reads it. The host then reports `noSpeech`.
- **Repeated start:** the handoff sends the same `requestId` and `desired: record` again with a higher `seq`. A host that has seen the request acknowledges the new `seq` and starts nothing, because a request records at most once. A host that has not seen it starts now.
- **New request:** the latest `requestId` wins, and the host cancels the earlier one.
- **Get the text:** the keyboard writes `finish` for the same request with a higher `seq`, like the tick. If the phase is `failed` and the recording is saved, the host answers with `transcribing` and writes the text from the file. If it did not answer the last probe, or does not acknowledge within 400 ms, the keyboard also opens the app. It opens it at once if the last failure was anything but `hostRestarted`: the same would most likely happen again, and the app's page says why and what helps. It stays the same request, so its text can come only once.
- **The microphone never replaces what was said.** While a recording or a kept text waits, or the host still writes one, a tap on it only opens the sheet of that dictation. So a new request means that the user has the old text, has thrown it away, or was told that nothing of it is saved.
- **Later:** the user wants the keys back and decides another time. The keyboard notes that in its own storage, and the text then waits as "Insert", also in the first field, because the user has typed something else since. If the microphone may still be on, as with a muted headset, the keyboard also writes `finish`: nobody is going to say anything more. "Get the text" takes the note back.
- **Throw away** writes `cancel`, like X. X itself does nothing once the dictation has stopped by itself, so a finger that lands late on the listening sheet cannot lose anything.
- **The text comes while the sheet asks "Throw it away?":** the keyboard does not insert it until the user has answered. Keep lets it in as if nobody had asked: by itself into the first field, and elsewhere as "Insert". Throw away writes `cancel`, and the host deletes the text with the recording.
- **Is the host there?** When the keyboard appears, it reads `status.json`, then posts a probe notification. A running host updates `updatedAt`. The keyboard can then show the right route before the user taps. A host answers only while it could start the microphone, or while a dictation is running. It could start the microphone while it is on screen or has a session. `canRecord` says the same in the file: when a session ends, the host writes `false` at once, so a keyboard on screen does not go on showing "Ready".

**Links:** the keyboard opens the app with `<scheme>://dictate?id=<requestId>` for a handoff, or `<scheme>://open?page=<page>` for a page (`setup`, `models`, `customize`, `glossary`, `clipboard`). Any app can open such links. The first starts nothing unless it names the request in `intent.json`, and that is either a `record` that has not expired, or a request that still needs its text and was not cancelled. The second only changes what the app shows. Both are a `HandoffLink`, so neither exists while the feature flag is off.

While a request is in progress, the keyboard reads the files every 200 ms and sends a probe every second. While the host records, the loudness tells it within 1.7 seconds that the dictation has stopped (section 5.2). In every other phase it takes 3.5 seconds without an answer. It then offers "Get the text" if there is a recording, and otherwise says that nothing is saved.

In the state `stopped`, the host may still live: its microphone gives nothing, but it answers. "Get the text" is then only the tick. If it has not answered since the sound ended, the keyboard opens the app as well.

There is no regular heartbeat. A heartbeat can claim a dead host is alive until it goes stale, and it writes to disk the whole session.

### 5.4 Delivery without duplicates

To insert a result, the keyboard:

1. checks that it has not expired (10 minutes, or `keepUntil`) and has no receipt;
2. creates the receipt with `claimedAt`, using an exclusive create that fails if the file exists;
3. reads the result again, and stops if it is gone;
4. inserts the text;
5. adds `deliveredAt`.

Two keyboard processes may see the same result, and only one can create the receipt. Step 3 covers a third process that arrives after the first one delivered and both files were deleted: its claim succeeds, but the result is gone. For the same reason the keyboard lists the receipts before the results when it deletes old receipts.

`insertText` gives no confirmation, so a crash between steps 2 and 5 leaves a doubt. Ezra never inserts automatically in that case. It offers the "Insert last dictation" chip and lets the user decide.

Automatic insertion also needs the same `documentIdentifier` as when the dictation started. The keyboard keeps that value in its private container. If it differs, the chip appears. In the iOS 27.2 Simulator the value changes during a handoff, so the chip appears after every one. Phones are **(unproven)**. iOS also reports no value for a moment while text changes, although the SDK says it always does. An unknown field never counts as the same field. A result with `keepUntil` also needs an intent that is less than 10 minutes old.

### 5.5 Crash and failure cases

The tests are `CrashTests`, `CutOffDeliveryTests` for a recording that was cut off, `SavedDictationTests` and `SoundDecisionTests` for a saved recording, and `LiveWordsTests`. `NoDuplicateTests` mixes all of it in random order.

| What happens | What the next reader sees | Result |
|---|---|---|
| A signal to the keyboard is lost | The files, on the next read. The keyboard also polls while a request is active. | No effect |
| The signal for a start is lost | No acknowledgement | The keyboard sends the request again as a handoff, see 5.3 |
| The signal for the tick or X is lost | `finish` or `cancel` in `intent.json`, which the host reads only at the next signal that it changed, or at a handoff | The recording goes on until then, or until the 5-minute limit. After the tick, the text comes late. After X, nothing is shown or inserted, but with live words the host goes on writing them to `status.json` until the recording ends |
| Host dies while recording | No new loudness, and no answer to a probe | The alarm after 1.5 seconds, and the sheet with "Get the text", see the next table. Without a saved recording, the sheet says so after 3.5 seconds |
| Host dies while transcribing | No answer to a probe | The same sheet after 3.5 seconds, without the alarm: the user has stopped speaking |
| The microphone gives nothing more, but the host lives, as with a muted headset | Answers to the probes, and no new loudness | The alarm and the sheet. "Get the text" is the tick. If sound comes back first, the listening sheet comes back too |
| The host is too busy to answer, but records | New loudness, and an old `updatedAt` | Nothing. The dictation goes on |
| `meter.bin` is not there or cannot be read, or its date is in the future | No loudness that proves anything | The probe and 3.5 seconds decide. No alarm in a dictation that goes on. A loudness that cannot be written any more looks like a recording that has stopped, and "Get the text" then works as the check mark |
| The clock is set forward in the middle of a recording | A loudness that looks old | At most one false alarm, until the next loudness about 0.1 seconds later |
| The loudness was written, and the host dies before it says `recording` | `preparing`, and a fresh loudness | As with a host that dies before the first piece |
| iOS pauses the host because the user went back early | No answer to a probe | The same. If the user opens Ezra again, it finishes from memory, and the text arrives, with `keepUntil` |
| Host starts again, also after a restart of the phone | Its own old request with a different `hostLaunchId` | Marked `failed(hostRestarted)`, with `savesSound` if its recording is there. The session is over. Damaged results and unfinished writes are deleted. A status that cannot be read yet stays as it is, or the host would forget which request has a recording |
| The host's answer comes after the keyboard has sent the request again | The same `record` with a higher `seq` | The host acknowledges it, and the recording that runs goes on |
| Keyboard dies before claiming | A result without a receipt | Inserted if the field matches, otherwise the chip |
| Keyboard dies after claiming | A receipt without `deliveredAt` | Chip only |
| Receipt cannot be written or read | An error | Chip only; without a receipt the chip inserts nothing |
| Keyboard dies after delivery | A complete receipt | Nothing more to do |
| Phone call, Siri, a change of the microphone, or a microphone that went silent | `transcribing` with `wasCutOff`, then a result with `keepUntil` and `ready`. And `canRecord: false` | The session ends, and the next tap opens the host. The keyboard raises its alarm and shows that the host writes what it has. The text goes in by itself, and the sheet says so until a touch |
| The same in the first moment of a recording | `failed(interrupted)`, and `canRecord: false` | "Interrupted, tap to try again" |
| iOS reports one interruption twice, in its new and in its old way | Nothing new | The first notice ends the recording. There is one end and one text |
| Session ends by time or by Stop | `canRecord: false` | The next tap opens the host. A recording that was running is transcribed first |
| User swipes the host away, and iOS tells it | `failed(hostRestarted)` if work was running, and `canRecord: false` | Keyboard knows at once. Without the warning it finds out through the probe |
| iOS refuses to transcribe in the background | No answer to a probe, because the host turns the microphone off and is paused | Keyboard asks the user to open Ezra, which finishes the text |
| Host dies after a cut, before it writes the result | `recording` or `transcribing`, and no answer to a probe | "Get the text", as with any host that dies |
| Host dies after the result, before it writes `ready` | `transcribing` with `wasCutOff`, and a result with `keepUntil` | The keyboard finds the text on its next read and inserts or offers it. The next launch leaves the text, and deletes the recording if it is still there |
| iOS pauses the host after a cut, before the text is written, or refuses to transcribe | No answer to a probe | The keyboard offers "Get the text", which opens Ezra. Ezra finishes the text, also hours later: from memory if iOS only paused it, and otherwise from the saved recording |
| The signal for a cut or its text is lost | The files | The keyboard polls while a request is active. Otherwise it reads them when it appears |
| A call of 40 minutes, and then the keyboard opens again | A result with `keepUntil`, and an intent that is older than 10 minutes | The text is offered, also in the first field |
| The keyboard opens in another field after a cut | The same, and another field | The text is offered |
| The user taps the microphone while the text of a cut recording waits | The same intent | The sheet says that nothing is recorded yet, and offers Insert, Later and Throw away |
| Keyboard dies after "Later" | Its own note | The next one shows the keys, with the line in the bar. Without the note, because it could not be written, the sheet opens again |
| Keyboard dies while the sheet asks "Throw it away?" | The intent as it was | Nothing was thrown away. The sheet opens again, or the text goes in |
| X at the moment of a cut | `cancel` in the intent, and perhaps a result with `keepUntil` | Nothing is shown or inserted, and the host deletes the text when it reads the intent, or at its next launch |
| Keyboard dies between the insertion and the sheet that says "Text inserted" | A complete receipt | The sheet does not come again. The text is there |
| Two keyboards see the text of a cut recording | One receipt | One inserts it, as with any result |
| The clock is set back after a cut | A result or an intent from the future | It counts by the distance, so a text is never kept for good, and one that may be old is offered |
| Keyboard older than the host | Two fields it does not know | It inserts the text without the message, for 10 minutes. The two always ship together, so this lasts only while an old keyboard still runs after an update |
| Host dies while it writes the status | The status before it, and a leftover `.status.tmp` that nobody reads | It can hold words. The first write of the next launch replaces it |
| Host dies during a recording with words | `recording` with the last words, and no answer to a probe | They stay on the sheet that says that the recording stopped, and in the file until the next launch, whose first write removes them |
| The keyboard opens after that, seconds or days later, as the same process or a new one | `recording` with words and an old `updatedAt` | The loudness is as old, so the first thing it shows is that the recording stopped, with the last words. It never shows "Listening…" again. For a dictation older than a day it shows no words |
| User taps the tick after the host died | The same | The words stay. After 3.5 seconds the sheet says that the recording is saved, or that nothing is |
| Keyboard dies or goes away while it shows words | The words of the running dictation, once the host has answered its probe | They are on the screen again. After the tick there are none, and only the text comes |
| Another keyboard process starts a new request | Another `requestId` in `intent.json` | The first one forgets the words of the old request |
| Words reach the host after the tick, X, a failure, nil or a new request | Nothing | The host ignores them |
| The disk is full when words change | The words before | The sheet stands still, and the dictation goes on. The unfinished file is deleted |
| The disk is full when the recording ends | Still `recording`, with words | As with any status that cannot be written, the keyboard waits and then says that Ezra stopped. The host has forgotten the words, so its next write that works removes them. It writes again when the dictation and the session end, and when it comes to the screen |
| Host dies while a choice for the keyboard changes, or the signal is lost | The old or the new `status.json`, never a part of one | The keyboard follows the file it finds, and reads it again each time it appears. The next time the app comes to the screen it writes its own saved choice |
| App updated during a request | An unknown `v` | File ignored |

**A saved recording.** Each row ends one process at one point. The tests name these numbers. H is the host, K the keyboard.

| # | What ends | On the disk | What happens next | Lost |
|---|---|---|---|---|
| 1 | H, before the first piece | `preparing`, no recording | K says after 3.5 seconds that Ezra stopped, above the keys | Nothing was said |
| 2 | H, between two pieces | `recording`, the recording | K raises its alarm after 1.5 seconds and offers "Get the text". H writes the text at its next visit to the screen, also without a tap | About 0.1 seconds |
| 3 | H, in the middle of a piece | The same, and perhaps half a sample | The same. The half sample is left out | About 0.1 seconds |
| 4 | H, after the tick | `transcribing`, the recording | K shows the sheet after 3.5 seconds, without the alarm, and offers "Get the text". H writes the text from the recording, also at its next visit to the screen without a tap | Nothing |
| 5 | H, after the result, before the recording goes | Both | K inserts or offers the text. H sets `keepUntil`, then deletes the recording | Nothing |
| 6 | As 5. K inserts, H starts before the first unlock, and later again | Receipt, result, recording | Before the unlock, H changes nothing. After it, H deletes the recording, then the result | Nothing |
| 7 | H, after the recording is gone, before `ready` | The result | K inserts or offers it. The next launch finds the result and says `ready`, not `failed` | Nothing |
| 8 | H, while it writes the text of a saved recording | The recording and `.tried` | H does not try again by itself. "Get the text" works, in the keyboard and in the app | Nothing |
| 9 | K, during the recording | As before | The next K reads the files and the loudness, and goes on, or offers "Get the text" at once | Nothing |
| 10 | K, after "Get the text", before the link | `finish`, the recording | The next K offers it again. H writes the text if the user opens it by its icon | Nothing |
| 11 | K, between the receipt and the insertion | An open receipt, the result | "Insert again?". H deletes the recording and leaves the result | Nothing |
| 12 | K, after X or Throw away on a request that has a recording | `cancel`, the recording | H deletes it at the signal, or at its next launch | By choice |
| 13 | As 12, and then K asks for a new dictation | Another request, the old recording | H deletes the old recording, then starts the new one | By choice |
| 14 | H, after "Throw away" in the app, before the recording goes | `cancelled`, the recording | The next launch deletes it. K offers nothing | By choice |
| 15 | The iPhone restarts, or its battery is empty | The recording, closed until the first unlock | Nothing is deleted or written over. After the unlock as in row 2 | The last seconds |
| 16 | The iPhone is full at the first piece, then H ends | No recording, `savesSound` nil | K raises its alarm after 1.5 seconds, and says after 3.5 that nothing is saved, with the last words | All of it |
| 17 | The iPhone is full later, then H ends | The beginning, `savesSound` false, `savedUntil` | K says how many seconds are saved and how many are missing. "Get the text" gives the beginning | The rest |
| 18 | The iPhone is full when the result is written | `failed`, the recording | "Get the text" works once there is room | Nothing |
| 19 | H while the iPhone is locked, and iOS starts it again for a finished download | A closed recording | Nothing until the unlock | Nothing |
| 20 | The clock is set back | A recording from the future | Its day begins now | Nothing |
| 21 | Nothing: iOS only paused H, and the link wakes it | The old run in memory, and `finish` | The old run ends first, or finishes the text itself. Its late reports cannot delete the recording of the new one | Nothing |

What stays open: an app that never runs again deletes nothing, so its last recording stays on the iPhone, protected, until the app is deleted. And a hidden keyboard cannot tell anybody that a dictation has stopped.

**The clipboard history.** `ProtectedDisk` is the only way to the disk, so the tests stop a process before each single change (`ClipboardClientTests`, `ClipboardHostTests`, `ClipboardStoreTests`, `ClipboardFilesTests`), and a random walk mixes all of it with two keyboards.

| What happens | What the next reader sees | Result |
|---|---|---|
| Keyboard dies before it saves `state.json` | The old one | The copy is still new. Opening the clipboard reads it, and if iOS does not ask, so does the next keyboard by itself |
| Keyboard dies after that, before or during the read, or while iOS asks | `isDone` is false, and there is no file | The copy is offered and only read on a tap. So a copy that ends the keyboard cannot end every keyboard |
| The same, and the keyboard knew that iOS does not ask | No `freedBy`, because it is taken away in the write before the read, and only the end of the read gives it back | The next keyboard reads nothing by itself until a new copy was read quickly again. So if iOS has begun to ask, and the user closes the keyboard instead of answering, the question does not come back by itself |
| Keyboard dies in a private field, before it has noted the copy there | The copy is still new | The next field that is not private adds it, if iOS does not ask |
| App dies after the user has copied something in it, before it says so. Or `status.json` cannot be written | An old `ownCopy`, or none | The keyboard takes a quick read of that copy for a proof. It then reads the next foreign copy by itself, and iOS asks once. That read is slow, so it is the only one. If the word comes later, the next look takes the proof back |
| Keyboard dies while it writes a copy, or before the rename | A hidden file | Never shown. A sweep deletes it after 10 minutes. The copy is offered |
| Keyboard dies after the rename, before it saves `isDone` | The file, and `isDone` is false | The copy is shown and also offered. A tap gives one card, because equal texts are one |
| Keyboard dies or goes away after a copy has joined by itself, before it has filled the symbol of its button | The file | The copy is there without its sign. The next opening shows its card among the others |
| The same, and then Clear all in either process, or the card is deleted | No file, and `isDone` is true | Nothing comes back |
| Keyboard dies while it writes a picture: before or after its folder, its mark for the backup, the original or the small one | A hidden folder with a part of it | As for a text. Never shown, deleted by a sweep after 10 minutes, and the copy is offered |
| Keyboard or app dies while it deletes a picture, which are several files | A hidden folder in `recent/`, also for a pinned one. The rename to that name is the first step. On a full disk that name does not fit, and what is left keeps its own | Never shown. The next sweep of either process deletes it, or the next load if it kept its name |
| Keyboard dies while iOS hands it a picture | All of the picture in the keyboard's own folder for temporary files, where iOS has put it. Once the keyboard has opened the file, it has no name any more | The next sweep of a keyboard deletes it, once it is 10 minutes old, because another keyboard could be reading it. Clear all in the keyboard takes it at once. The app cannot reach that folder |
| Keyboard dies after it has put a tapped picture on iOS's clipboard | A new count, and a copy with Ezra's mark in its types | Every keyboard knows the mark and leaves the copy alone. Nothing has to be saved for that, so there is no moment in between |
| Keyboard dies between saving a repeated text and deleting its older file | Two files with one text | Shown once. The next load deletes the older one |
| Keyboard dies while it pins, before the rename | The copy among the recent ones, and perhaps an empty `pinned/` | It is not pinned, and the user can hold it again |
| Keyboard dies after the rename, for a pin or an unpin | The copy in its new place | Done. There is no moment in which it is in both places or in none |
| Keyboard dies in the middle of its own Clear all | `isDone` is true, and some copies are left. Or nothing has happened yet | They are shown, and the user can tap again |
| Keyboard dies while it makes the folder of a generation, or before it notes the generation | A part of the folder, or all of it, and the old `state.json` | The next keyboard finishes the folder and notes it. Nothing is saved before both are there |
| App dies before it has saved the user's choice | Everything as before | The switch in the app still shows the old choice, and the user can tap again |
| App dies after saving the user's choice, before publishing it | The old status, and the folder | The app publishes and erases each time it comes to the screen. Until then the keyboard goes on |
| App dies after publishing, before erasing | The new status, and the old folder | The keyboard erases it when it follows the new status. The app does it too when it next comes to the screen |
| App dies after saving another form or another time, before publishing it | The old status | The keyboard goes on with the old choice until the app next comes to the screen |
| The same choice is lost, because iOS had not written the settings to the disk yet | The same generation with a lower `revision` in the settings, and the new one in `status.json` | A visit takes the one with the higher `revision` and saves it |
| The iPhone goes off after the app has published, before iOS has written the app's settings to the disk. Or the settings are lost, or this build cannot read the choice in them | An older choice in the settings, or none, and the new one in `status.json` | A visit takes the newer of the two and saves it. So an "off" that is in `status.json` is not taken back, and the switch does not show "off" while the keyboard keeps copies |
| The same, but the app could not write the new choice to `status.json`, or it started again before the first unlock and could not read it there | The older choice, and no folder | The older choice counts, because nothing else is left. If that is "on", the switch shows "on" while the keyboard says "off" and keeps nothing. Off and on again repairs it. If the iPhone went off before the app had erased the folder, the old history goes on, and a keyboard that has not followed that "on" yet begins an empty one |
| The app starts before the iPhone was unlocked for the first time since its restart | iOS answers as if nothing had been saved | The app publishes no choice, and the lack of one erases nothing. It reads its settings again when it comes to the screen, before it erases anything |
| App or keyboard dies between hiding a retired folder and deleting it | A hidden folder | Nobody can show it or save into it. The next sweep of either process deletes it |
| `status.json` cannot be written, but the folder was erased | "On", and no folder | The keyboard keeps nothing, because the folder of a generation is made only once. `publish` returns false, the page in the app says that it could not finish, and the app tries again at each visit |
| The same, and no keyboard has followed that "on" yet | "On", for a generation without a note | The keyboard begins an empty history, although the user has switched it off. The app knows that it could not finish. Its next successful visit ends this |
| Neither can be done | Everything as before | The page says so, with "Try again". It never says "erased" then |
| The signal is lost | The old options in the keyboard | A save fails, because the folder is gone, except in the next row. The keyboard reads the status again when it next appears |
| iOS pauses a keyboard while it begins a generation, before it makes the folder. The app retires that generation and finds nothing to erase | "On" in the keyboard, a folder, and a note in `state.json`, for a generation that is retired | The keyboard keeps copies in it until it reads the status again. Then it erases them. The app does it too when it next comes to the screen, and the time of each copy holds in any case. So a keyboard has to read the status before its first look each time it appears |
| A keyboard that iOS had paused follows an old status | A newer generation | It erases only what is older than the generation it knows, and once a keyboard has noted the newer one, `state.json` stops it from beginning the old one. The history of the other keyboard stays |
| The history is switched off or erased, or something else is copied, while iOS asks | Another `state.json`, or another count | The text is dropped |
| The user clears everything in the app, and no keyboard has seen the last copy yet | `cleared`, and an older generation in `state.json` | The first keyboard that follows the new generation notes `wasClearedInApp`. Nobody can tell whether the copy is from before or after, so it is offered and not read. The next copy is new. If the keyboard dies before it has saved that, the next one does the same again |
| The same, and the app dies before publishing it. The keyboard goes on and keeps later copies | The new generation only comes with the next visit of the app | The last of those copies counts as finished, because its count is the remembered one. So the later copies, which that visit erases, do not come back |
| The same, and the phone restarts before a keyboard follows it | A lower count, and the same copy | The copy is offered and not read |
| The same, and the user switches the history off and on before a keyboard follows it | The `cleared` of the Clear all, in the generation of the switch | As if there had been no switch: one copy is offered and not read |
| One keyboard saves while another clears everything | `isDone`, which Clear all saves before it lists the files. A save looks again after the rename | The copy is deleted by one of the two |
| Two keyboards look in the same second and both find a new copy | One or two reads, and one or two files | One card. If both have read, both show their sign |
| Two keyboards save the same text | Two files | Shown once, and the older one is deleted |
| One keyboard pins a text while another saves the same text | One file in each place | Shown once. The pinned one stays, and the other is deleted |
| Two keyboards pin or unpin the same copy | One rename wins | The other one finds it there already, or fails and shows what is there now |
| One keyboard unpins a copy while another loads the history, after it has read the pinned ones | The same UUID in both places | The load knows it and leaves the file alone. The copy is shown as pinned until the next load |
| Two keyboards pin two copies, and there was room for one | 21 pinned copies | All are shown. No pinned copy is ever dropped, and the next pin is refused |
| A copy is pinned while its time ends, or while another keyboard erases it | No file under the old name | The pin fails, and the card is gone. No file of a picture goes while the picture still has its name, so a pin never keeps a part. Only on a disk that is full to the last block it can, and the next load deletes that part |
| A copy is pinned while the app retires its generation | No folder | The pin fails. `pinned/` is made without the folders above it, so a retired generation does not come back |
| Two keyboards save `state.json` in the same few milliseconds | The last one | At worst one copy is read, offered or dropped once more than needed |
| The app sweeps while the keyboard saves | An old name goes, a new one stays | They never touch the same file |
| The user chooses a shorter time, and the signal is lost | The longer time in the keyboard | The app has erased what is over the new time. Copies that come later may stay longer than chosen, until the keyboard reads the status the next time it appears |
| The user chooses a longer time, and the signal is lost | The shorter time in the keyboard | Its next sweep would erase copies that the user has just chosen to keep, and nothing brings them back. So each time a keyboard appears, it has to read the status and call `follow` before it sweeps or shows the history |
| A copy that is over its time cannot be deleted | The copy, until a sweep succeeds | The page in the app says that it could not finish. Each sweep tries again |
| Nobody has said how long copies stay: the app starts before the first unlock, or the keyboard finds no `clipboard` | Nil | A sweep takes the longest time, 7 days, so that nothing is erased too early |
| A sweep, an erase or a status comes twice | Nothing left to do | No effect |
| The phone restarts | A lower count, and the same copy | The copy is offered and not read |
| The clock is set back | A copy dated in the future | More than a minute: erased, because nobody knows how old it is |
| Full disk | `state.json` or the copy cannot be saved | No read without a saved `state.json`. What was there stays. Erasing needs no space: if not even the hidden name fits, a picture or a retired folder is deleted directly. Half a picture is deleted at once |
| Two keyboards pin pictures while a third one saves one, so that all pictures have more than 100 MB | More than 100 MB | The next load deletes the oldest ones that are not pinned |
| `state.json` is damaged | Nobody knows the last copy | Every copy is offered and not read, until one look has saved it again. The generation counts as a new one, so it gets a folder if it has none |
| The phone is locked | Names, and files that cannot be read | "Cannot be read now". Nothing is written, so nothing is lost |
| Full Access is switched off | The keyboard can only read the App Group (section 3.1) | It adds nothing and can erase nothing. It does not show what is over its time, but only the app can erase it: by a sweep, Clear all or switching the history off |
| One copy cannot be read | The others | It is left out and left alone, and expires by its name |
| App updated, and the old keyboard still runs | Fields it does not know | It goes on. A build from before the clipboard has none. One from before the pinned copies does not show them and leaves them alone, shows cards, and erases the others after 24 hours |
| New keyboard, and a status from an older app | No `clipboard` | The app has not said anything: nothing is kept, and only what is over its time is erased |
| New keyboard, and a status from an app that knows neither the form nor the time | No `layout`, `hoursKept`, `revision`, `cleared` or `ownCopy` | Cards, and 24 hours. After Clear all, a copy that no keyboard has seen counts as new. Without `ownCopy`, a copy made in the app can pass for a proof, as above |
| `state.json` from an older build | No `freedBy` | iOS may ask, so nothing is read by itself until a quick first read |
| An older build that knows texts only is installed over this one, or still runs | Folders that end with `.image` | It shows none, counts them among the pinned ones, and erases them on time, with Clear all and with their generation. It keeps no pictures itself |
| An older build without a clipboard is installed over this one | It knows nothing of the folder | The copies stay on the disk until a build with a clipboard runs again. Only deleting the app erases them before that |

**What was learned.** `MemoryHostTests` stops the app and the keyboard before each single change to the disk, `LearnedDictationTests` holds what a dictation teaches, and `NoDuplicateTests` mixes that with everything else. `MemoryLearningTests`, `MemoryPageStateTests` and `MemoryEditTests` do the same for the app, from the deleted text to the page.

| What happens | What the next reader sees | Result |
|---|---|---|
| The keyboard dies before it saves | The old `typed.txt` | At most 50 words are missing |
| A process dies before the rename | The old file, and an unfinished one | The writer of that file deletes the unfinished one at its next save. If nothing is saved any more, the keyboard does it when it next appears, and the app when it next looks for forgotten words, once the file is 10 minutes old, or if its date lies in the future: a younger one can belong to a save that is going on. A keyboard that iOS has paused for longer loses nothing by it. Its rename fails, and its words wait in memory for the next save |
| The host dies after it has deleted a delivered result, before it has counted it | No result | The words of this dictation are not learned. Nothing on the disk can make them count later, or twice |
| The user erases, switches off or changes something while the app counts a text | Other options than when it began | It counts again, from the files as they are now. If the generation is another one, or learning is off, it drops the text |
| A delivered result cannot be deleted | The result, and its receipt | Nothing is learned yet. The next clean-up tries again |
| The keyboard dies between the insertion and `deliveredAt` | An open receipt | Nobody knows whether the text went in, so nothing is learned |
| The host dies after it has written `yours.json` or `spoken.txt`, before `status.json` | The old `revision` | The keyboard reads the files whenever it appears, so it has them then |
| The host dies after it has written a correction to `yours.json`, before the glossary, or the glossary cannot be written | The new spelling, and the old glossary | The keyboard offers the new spelling, and a dictation still writes the old one. If the host lives, the page says so |
| The host dies after it has written a Forget to `yours.json`, before the glossary, or the glossary cannot be written | The mark, and the old glossary | The word is not offered and not learned, and a dictation still writes it. If the host lives, the page says so |
| A dictation is counted between Forget and Undo | A `spoken.txt` without the word | Undo brings the word back, with what was typed of it. What was spoken of it starts again |
| The host dies after it has published a new generation, before its folder is there | A generation without a folder | The keyboard uses nothing and learns nothing. The next visit of the app makes the folder |
| The host dies before the old folders are gone | Folders that nobody reads | The next visit deletes them. Until then the page does not say "erased" |
| A keyboard saves into a generation that was erased | No folder | The write fails, and nothing comes back. It never makes a folder |
| Two keyboards save at the same time, or iOS pauses one in the middle of a save, for hours, while another one learns | A file that is no longer the one that was read | Each looks at the file once more right before the rename. If it has changed, the save starts over with the new one, so nothing of the other keyboard is lost. What remains is the moment between that look and the rename. There is no lock, because iOS ends a process that is paused while it holds one in the App Group |
| The user forgets a word, and a process dies before the files are clean, or nobody types or dictates any more | The word in `typed.txt` or `spoken.txt`, and its mark in `yours.json` | It is out of use at once. The keyboard cleans its file whenever it has read the files, also while learning or all of it is off. The app cleans its own one after Undo has ended, and at each launch and visit |
| A process dies while it cleans | The old file | The same step comes again. Twice changes nothing |
| The user takes a Forget back after the keyboard has cleaned | The word is allowed again, and `typed.txt` no longer has it | It counts from nothing there. What the user has added or corrected is back, and so is what dictations have counted, because the app cleans only after Undo has ended |
| A line is damaged | The others | It is skipped, and gone after the next save. If a forgotten word stands only there, nobody notices it, so it stays until then |
| The first line of `typed.txt` or `spoken.txt` is damaged | Nothing that can be used | The file counts as empty, and its writer replaces it at the next save. Until then, forgotten words can still stand in it |
| `yours.json` is damaged | An error | Nothing is used or learned, because nobody knows what was to be forgotten. It is never written over. Only erasing everything helps |
| A file is from a later build | An error | The same, and it is left alone |
| The iPhone is locked, or the disk is full | Files that cannot be read or written | Nothing is said. A keyboard that has read the files before keeps the last 200 words in memory for the next save. One that has not learns nothing. A file that cannot be read is never taken for a missing one |
| The app's settings are lost | A folder that is later than every choice | The app goes on with it |

### 5.6 How long data is kept

| Data | Deleted |
|---|---|
| Glossary | When the user deletes an entry, forgets the word that it writes, or deletes the app |
| Audio of a dictation, in memory | Chunk by chunk, once each is transcribed. All of it when the dictation is cancelled or fails. After a cut it is transcribed like any other |
| Audio of a dictation, in its file | Once the text is written, when nothing was said, or when the user throws the dictation away. If there is no text yet, because the host died or something failed: at most one day after the last word, together with its text, at the next run of the host |
| Audio in the hidden page of the keyboard | A tenth of a second at a time, as soon as it is passed on. All of it with the page |
| Audio of the keyboard test | Each buffer is measured where it arrives and dropped. Only a count and the loudest sample remain, until the panel closes |
| Audio outside a dictation | Never written to disk; only the last 0.4 seconds are in memory |
| Words of a draft | When the dictation ends. Until then they are in the app's memory. They are also in `status.json`, see the next row. Times, numbers and the names of errors remain in memory until the app closes |
| Words of a dictation in `status.json`, at most the last 2,000 characters | In the write that ends the recording: at the tick, X, a failure, a cut, the 5-minute limit or a new request. Earlier if there will be no more words |
| The same words in the keyboard's memory | When the text arrives, when the dictation is thrown away or its sheet is closed for good, or when the keyboard leaves the screen |
| Result text | When the receipt shows delivery, or after 10 minutes |
| Result text of a recording that was cut off or saved, or that came late (`keepUntil`) | When the receipt shows delivery, when the user starts another dictation, or one day after the last word |
| Receipt | By the keyboard, once its result is gone |
| Copied text, links and pictures | 24 hours after they were added, or the 1 hour or 7 days that the user has chosen, each on its own. At most 50, and at most 100 MB of pictures: the oldest one that is not pinned goes first. All of them at once by Clear all, and by switching the history off |
| Pinned copies | When the user unpins them (then their time starts again) or deletes them. All of them by Clear all in the app, and by switching the history off. Clear all in the keyboard leaves them. At most 20 |
| Words, pairs and phrases that were learned, with their counts | When the user erases all of them in the app. The least useful ones go when there are too many. Never the text they come from |
| A word that the user forgets, and every pair and phrase with it, except inside what he has added or corrected himself (5.8) | Out of use at once. Out of `typed.txt` when a keyboard has next read the files: within a moment if it is on the screen, otherwise when it next appears, whatever the switches say. Out of `spoken.txt` when the page no longer offers Undo, or at the next launch or visit of the app. If the keyboard dictates itself, out of both together. **Without Full Access no keyboard can write, so then only erasing everything takes it out of `typed.txt`**. Two rare leftovers can hold it longer: an unfinished file, until a keyboard or the app comes again 10 minutes later, and a damaged line or file, until the next save |
| The text of a dictation whose words are being counted | In memory only, until they are. That takes moments, and it is dropped if the process dies, if learning is off, or if the user erases everything |
| What the user had before the last change on the page, for Undo | After 8 seconds (20 with VoiceOver), with the next change, or when the user leaves the page. In memory only |
| Marks of words and phrases that were used once | After 10,000 more words, or when they are used again |
| The end of what the keys have typed, in the keyboard's memory (`TypedText`) | As further words come, so that two or three are left and never more than eight. All of it when the message ends, when something else changes the text, and in a private field |
| The words since the last save, one after the other, with what each changes in the counts, in the keyboard's memory (`TypedMemory`) | At the next save: after 50 words, or when the keyboard goes away. If nothing can be saved, the last 200 words wait |
| What the user has added or corrected (`yours.json`) | When the user forgets it or erases everything |
| Half a copy, after a crash | After 10 minutes |
| A picture that iOS was handing to the keyboard when that died | After 10 minutes, or by Clear all in the keyboard. Only the keyboard can do that. iOS empties the folder too, when it likes |
| Which copy was seen last (`state.json`) | Kept until the keyboard is deleted. It is a generation, three numbers, two values that are yes or no, and a file name, and never what was copied |

A copy goes when it is due if the keyboard is on the screen then. Otherwise it goes as soon as the keyboard or the app is next opened, whichever comes first, and whatever the app has said about the history. Neither runs in between, so until then the file is there and nobody shows it. Without Full Access only the app can erase, so then the copy waits until the app is opened.

The host deletes results and recordings, so if iOS kills it first, they stay until its next launch. If the keyboard is the host, that is the next time it appears, in any app. The keyboard treats it as expired when its time is over. The same is true for the words of a dictation that iOS killed in the middle: they stay in `status.json` until the host is next launched. The keyboard shows them on the sheet of that dictation, for a day at most. If iOS launches the host before the first unlock after a restart, its files are still closed, and the words go when the host comes to the screen. Transcripts, words of drafts, audio and copies are never logged.

### 5.7 The clipboard history

The keyboard reads iOS's clipboard and writes the history. The app can only switch it on and off and erase it. `ClipboardClient` decides for the keyboard: it gets plain facts that iOS gives without asking the user, and says whether to read. It never touches `UIPasteboard`. `ClipboardHost` decides for the app: the order of its steps, and whether something is left to do. It erases with `ClipboardEraser`, which reads names, and never what was copied.

**When the keyboard looks.** `ClipboardKeeper` decides that, and what the panel shows. The controller only says when the keyboard appears and goes, when the panel opens and closes, when a sheet of a dictation covers everything, and for each new copy what is around the keyboard (`ClipboardSurroundings`).

- It looks when the keyboard appears, once a second until it goes, when the panel opens, and when the user taps the offer. Behind a sheet of a dictation it does not look, so that nothing disturbs it, and it catches up afterwards with the last copy. While the history is off, it does not look at all.
- The look each second asks iOS for the count and the number of items only. If both are as before, and the app has said nothing new about its own copy, it ends there and opens no file. Otherwise it asks for the types too. That takes 1 to 3 ms on an iPhone and asks the user nothing.
- Several copies within one second count as one: iOS only has the last.
- iOS can take a keyboard away without telling it. Its keeper then goes on, as [an iPhone has shown](docs/device-runs/2026-12-24-clipboard-counts.md), and stops at its next look, because its controller is gone (`surroundings` is nil). Otherwise it would note a new copy as unfinished, and the next keyboard would only offer it.
- Only one look runs at a time, because iOS can keep a read waiting for the user's answer as long as he likes. Meanwhile the panel shows what is kept. An answer that comes after the panel has closed changes only the files, and a panel that has closed before iOS was asked reads nothing. If it closed in the last moment, after `state.json` was saved, the copy is unfinished and is offered the next time. Where iOS does not ask, the read goes on all the same, because giving up there would also give up the knowledge that iOS does not ask.
- When a copy has joined, the keeper tells the controller once (`onJoin`). Nothing that was copied goes along.
- Copies that are due are erased when the keyboard appears, also while the history is off. After that it waits for the next one, but never longer than 60 seconds, so that a changed clock is noticed.
- The texts are in memory only while the panel is open, and for the moment in which a new copy is compared with the others and saved. Of the pictures, only the small ones of the cards on the screen are.
- `Pasteboard` in the keyboard is the only file that asks iOS, on a queue of its own, so that no key waits for a copy.

**When a copy is read.** iOS counts the changes of its clipboard, and `state.json` holds the count of the last copy that was dealt with:

| The count now is | Meaning | The keyboard appears | It looks once a second while it is on the screen | The user opens the clipboard | The user taps the offer |
|---|---|---|---|---|---|
| higher, or nothing is remembered, and iOS may ask | A new copy | | Offers it | Reads it | Reads it |
| higher, and iOS does not ask | A new copy | Reads it | Reads it | Reads it | Reads it |
| higher, iOS does not ask, and the field is private | A new copy | Offers it | Offers it | Reads it | Reads it |
| the same, not finished | A crash, a refusal or a full disk | Offers it | Offers it | Offers it | Reads it |
| the same, finished | Kept, erased or left out | | | | |
| lower | The iPhone was restarted, and the copy is from before | Offers it | Offers it | Offers it | Reads it |
| higher, and `wasClearedInApp` | A copy that may be from before a Clear all in the app. The first look at the known count takes this mark away, because every later copy is new | Offers it | Offers it | Offers it | Reads it |

**A copy that was dealt with is never read again without a tap.** This is what keeps an erased copy from coming back, and it is why `state.json` is saved before the read and not after it.

**Whether iOS asks.** No app can see that setting, so the keyboard concludes it from what a read does. A wrong conclusion costs the user one tap or one question:

- **It takes one proof:** the first read of a copy from another app that gives a text in less than half a second. A question on the screen takes longer: on an iPhone a read took 0.03 seconds without one, and 2.5 with one.
- **No proof:** a copy that the app itself may have made, because iOS never asks for those. That is any copy at which `ownCopy` is not what it was at the last one. It is asked for before iOS's count, so that it is never about a copy that the look has missed. A second read of the same copy, because the user has allowed that one already. A read that gives nothing, or spaces. Any read by a caller that does not say what is around it.
- **It ends at once** when a read is slow or refused, also if the text comes too late to be kept. So if the user lets iOS ask again, there is one question that nobody has tapped for, and no second one. A slow copy from a Mac nearby does the same, and the next opening brings the freedom back.
- **Even then nothing is read by itself** if an app has marked it as secret, if the count is not higher than the last one, if it may be from before a Clear all in the app, or in a private field: one that says it is for a password, a code or the number of a card. The copy is then noted, and offered in the next field too. Most apps do not say what their fields are for, so no text for the user promises this.

- **Never read, not even on a tap:** a copy that an app marks with a type name as secret, temporary or made by a machine, and one without a text, a link or a picture. iOS has marks of its own (it expires, it stays on this iPhone, it is concealed), but no way for another app to read them. So a copy that has only those is read and kept.
- **Not kept:** a text of more than 30,000 bytes, spaces alone, a picture of more than 5 MB or more than 4 million pixels (50 million for JPEG and HEIC, 2 million for GIF), and one that cannot be opened.
- **Most passwords have no mark,** also those from password apps. Ezra keeps them like any other text. A test holds this, so that no text for the user promises more.
- **An emptied clipboard** takes its copy out of the history, if the count is the remembered one or the next. Password apps empty it after a while. If the file cannot be deleted, each look tries again as long as the clipboard stays empty. This is a help and no promise: if something else is copied before the next look, nobody can tell.

**Pictures.** A keyboard has little memory, so a copied photo is never decoded as a whole if that can be helped, and never kept that way:

- iOS writes the picture into a file (`NSItemProvider.loadFileRepresentation`). `ClipboardThumbnail`, the only file in the keyboard with ImageIO, asks what it is and how large before it decodes anything, and makes the small picture for the card. It goes by the file and not by what the other app calls it, because a WebP that is offered as a JPEG needs far more memory. The original is copied from file to file through memory that iOS can take back at any time. iOS's file is deleted as soon as it is open.
- **What counts as one:** PNG, JPEG, HEIC, HEIF, GIF, WebP and TIFF. An app often offers several, the best one first. Ezra takes the first one that is small enough. If one copy has several pictures, only the first is kept.
- **Text and picture together:** real text wins, as from a table or a document. The address of the picture is no real text, and neither is the sign that stands for a picture inside a text. If the picture cannot be kept, its address is.
- **Two equal pictures are one card.** Only two with the same number of bytes are ever compared, so nothing has to be read otherwise.
- **All of them together** have at most 100 MB, without the small ones. The oldest one that is not pinned goes first. If the pinned ones leave no room for a new one, the user is told, and a tap adds it once another one is unpinned.
- **A tap** cannot put a picture into a field, because iOS lets a keyboard type text only. So the keyboard puts it on iOS's clipboard, for this iPhone only, and the user pastes it. That copy carries a type of Ezra's own, `PasteboardFacts.ownMark`. A keyboard that sees the mark notes the copy as finished and never reads it: it is in the history already, and a read of it would prove nothing about iOS.
- **How long iOS took** is measured until iOS has given the first file, and not until the small picture is made. A large picture from a Mac nearby can still look like a question.

**Pinned copies** come first, and have no time. Pinning is one rename into `pinned/` with a new time and the same UUID, and unpinning is one rename back. The 21st is refused, because dropping another one would lose what the user chose to keep. A text that is pinned is not added a second time when it is copied again. An emptied clipboard does not take a pinned copy. Clear all in the keyboard erases the others. Clear all in the app erases everything, because the app does not open copies and could not say what it had left. A copy that was unpinned is like any other again, also for an emptied clipboard: Ezra finds it by its UUID.

**Form and time.** `layout` and `lifetime` in `ClipboardOptions` belong to the user and not to a generation, so Clear all and the switch keep them. Another time counts for the copies that are there, because their names hold when they came. The app erases what is over it at once, and asks before it makes the time shorter. The keyboard does it at its next sweep.

**On, off and Clear all.** Each makes a new generation (`ClipboardOptions`). Clear all also notes its generation in `cleared`, so that what is on the clipboard then does not join the new history by itself, also if no keyboard has seen it. The switch does not, because the page says that the last copy joins after it. It passes on the one of the last Clear all, which perhaps no keyboard has seen yet. The app saves the choice, publishes it, and erases, in this order (`ClipboardHost.change`). A step that fails does not stop the next one. Each time the app comes to the screen, it publishes the choice again, deletes what is over its time, and erases (`ClipboardHost.visit`). Two visits in a row change nothing. The keyboard makes the folder of a generation once and notes it in `state.json`. If the folder is gone later, the generation is retired, and the history is off until the app names a new one. A save never makes a folder.

### 5.8 What was learned

The keyboard learns which words the user writes and which follow each other, from the keys and from dictations. It is a count and no language model. `Memory` in `EzraFormatting` understands the files, and never sees one. `KeyboardMemoryStore` and `MemoryHost` in `EzraIPC` move them, and never look inside.

**Who reads and writes.** Both sides read all three files and add them up in memory (`Memory`). Each file has one writer, and no file holds a sum of two, so nothing can be counted twice. Without Full Access a keyboard can still read, so it uses what was learned and learns nothing.

**`typed.txt` and `spoken.txt`** are plain lines. Each stands alone, so a damaged one costs no more than itself. They are sorted by what they hold, so their order does not say when something was written.

| Line | Holds | At most |
|---|---|---|
| `memory 1 <salt> <words>` | The first one: version, salt of the marks, how many words were finished | 1 |
| `n <unknown> <offered>…` | How many of them no English list knows, and for each thousand how many the bar had before they were finished. The last thousand still counts | 20 thousands |
| `w <word> <uses> <last> [<Capitals>] [!]` | A word in small letters, how often, its usual capitals, and `!` if the user has taken it from the bar | 3,000 |
| `p <word> <word> <uses> <last>` | Two words of which the second came right after the first | 6,000 |
| `g <words> <uses> <last>` | A phrase of three to five words | 400 |
| `e <emoji> <words> <uses> <last>` | An emoji that the user has taken for a word. Only in `typed.txt` | 200 |
| `f <last> <mark>…` | Marks of words that were used once, 32 bits each, with a salt | 8,000 |
| `c <last> <mark>…` | The same for phrases | 2,000 |

- **There is no date.** `<last>` counts in thousands of finished words.
- **Size.** A writer never writes more than 512,000 bytes: the least useful lines go first. A reader refuses more than 2,000,000, so it can always read what was written.
- **Marks are no secret.** Somebody who has the file can try a dictionary and learn which ordinary words were used once. They have no order and do not say which belong together. The privacy page says so.

**What may be written down openly.** Nobody should be able to put a message together from these files (`MemoryLearner`):

- A word at its second use, if at least 30 finished words lie between the two. So what is typed twice to confirm it stays a mark. A new process cannot know how long ago the first use was, so it waits for 30 words of its own, unless the thousands show it.
- A pair at its second use, 30 to 500 words after the first, and only while the same process lives. After 500 words, the first use counts as never seen: in a process that never ends, more and more pairs could be read otherwise, and in the end whole sentences. The first use of a pair is never on the disk, also not as a mark.
- A phrase one word at a time: the two words that it begins with have to have come three times, each longer beginning has to be there already, and each use counts only 30 words after the last. With two times instead of three, somebody who tries every word against the marks could put half as many sentences more together.
- Only letters and apostrophes, 2 to 24, and not three equal ones in a row. Single letters only inside a pair or a phrase, and never two in a row. Nothing with a digit, no address, and none of the words that the keyboard never offers. A pair or a phrase never crosses the end of a sentence.

**`yours.json`** has a version of its own, `v`, like the glossary: `salt`, `words` and `forgotten`. An entry of `words` has `text`, and optionally `was` (spellings whose counts now count for it), `emoji` (if the text stands for one), `pinned` and `addedByUser`. One with none of them means that the user has said that a word is right. `forgotten` holds salted marks of 64 bits and not the words, because nobody wants to find here what he wanted forgotten. There are at most 1,000 `words`, of at most 60 characters and six words each, and then a new one is refused. There are at most 1,000 marks too, and then the oldest one goes. The two limits do not touch each other, so Forget always works.

- A word that was forgotten is not learned, offered or shown, and neither is a pair or a phrase with it. Its lines go at the next save of each file. Adding it by hand takes it off the list.
- **One question for the page and the files.** Both ask `YourWords` about each line as it was counted. So the page shows the sum of what the files keep, and nothing that it does not show goes on counting.
- **A correction also counts inside a longer text**, for one word and for several. After "zanthemay" was corrected to "Zanthe May", "hello zanthemay" is "hello Zanthe May". Where two of them fit, the longer one counts.
- **What the user has added or corrected stands above a mark.** Forgetting "may" takes "in may" away, but not "Zanthe May" and "hello zanthemay": the user has written that name himself, and the page goes on showing it. Forgetting "Zanthe May" takes all of that away, in both spellings. A mark only counts for less where all of it lies inside such a text. If "call Kasun" is pinned and "Kasun Perera" was forgotten, "call Kasun Perera" is hidden.
- What was forgotten in one spelling is forgotten in all that the user has corrected, whatever came first. Forgetting "velvet Thunder" also hides the "velvet thundar" that the files have counted.
- **A correction hides nothing that could be seen until then.** Somebody forgets "call nethmy", keeps "call Nethmi", and then corrects "nethmy" to "Nethmi". The two are now the same, so the mark of the wrong one goes, and what the files still have of it counts for the right one. If "call Nethmi" was forgotten, or both were, the mark stays and both are forgotten: a correction brings nothing back. That also holds for a longer text with some words in it that were forgotten in the right spelling. Only the counts tell what could be seen, so the app corrects with `Memory.save`. The value from before still has the mark, so Undo leaves the counts of the right one alone.
- **An emoji that gets another word** just leaves the old one, and takes no other mark away. The old one is forgotten for this emoji, and so is each longer text of this emoji that begins with it: "👍 thumbs up" goes with "👍 thumbs", as when the user forgets "👍 thumbs". Nothing else is.
- **Two that become one keep the pin.** If "Nethmi" is pinned and "nethmy" is corrected to it, or "Nethmi" is added again, it stays pinned, whatever the switch says there. To take the pin away, the user opens "Nethmi" itself.
- **A word of its own again.** If "nethmy" was corrected and the user then adds it by hand, or corrects something else to it, a "call nethmy" that was forgotten as "call Nethmi" can be seen again if its file was not cleaned before. That is accepted.
- **Limits of the look.** A text replacement can be long, and the bar waits for the answer. So at most seven words are looked at together, which is more than a line of a file has, and at most 1,000 mixtures of their spellings. The text as it stands is always one of them, and so is the text as the user wants it. Where two corrected texts overlap, as "call zanthe" and "zanthe perera" do in "call zanthe perera", the text can be read in two ways. Then a later correction can still show something that was forgotten.
- **Out of the files.** Hiding a word is not enough, because the file still says it. The keyboard cleans `typed.txt` after each time it has read the files (`TypedMemory`), also where nothing new is learned, because "From what I type" is off or all of it is. The app cleans `spoken.txt` with `MemoryHost.removeForgotten`. That reads the marks from `yours.json` itself, does nothing where nothing has to go, and can be called at any time and more than once.
- **Undo** saves the value from before (`YourWords`). It promises that the word may be used and learned again, and that what the user has added or corrected is back. It does not promise the counts in `typed.txt`: a keyboard that was on the screen after Forget has cleaned them already, and then the word starts again from nothing there. The counts of dictations are there too, because the app waits with `removeForgotten` until Undo has ended. Only a dictation that is counted in between writes `spoken.txt` without the word, and then it starts again there as well. The next change on the page ends it too, and then the app cleans before it writes that change: afterwards `yours.json` also names what is forgotten only now. After Undo the page reads the files again. If the word is gone from them, the app saves it as right (`confirm`), so that it stays on the page.
- **Before the first visit** after a start in the background, the app writes its files and tells the keyboard nothing. It has not looked for its model yet, and would say that there is none. The keyboard reads the files when it next appears.

**Learning from what is typed.** `TypedText` is the only record of what the keys have typed. `AutomaticChange` looks at the word at the cursor in it, and learning takes the words before that.

- A word is taken when the next one is finished too, or when the message ends: Return that sends, a field that the app has emptied, another field, or a keyboard that goes. It has to stand in the text as iOS showed it last. A letter that iOS shows late is waited for, and the word comes with the next key.
- Not taken: a word of which a part did not come from the keys or the bar, a text replacement, a word that is alone in its field, and everything in a field that is private or wants no words. The keyboard says so to `TypedText` before each key, and the record is then emptied at once.
- What was typed before a dictation, a pasted text or a moved cursor and was not taken yet is lost. If iOS shows no text although the field has some, it is lost too. That stores less, and costs two or three words.
- `TypedMemory` counts in memory, and the bar has the new counts at once. A save reads the files again, adds what waits, looks once more whether `typed.txt` is still the one that was read, and replaces it. So nothing of another keyboard is lost, and a word that was forgotten in the app meanwhile does not come back. If a save fails, the next one comes after 50 more words, or when the keyboard goes.
- `MemoryKeeper` in the keyboard says when, one step after the other and never on the main thread. If `status.json` cannot be read, it goes on using what it has and learns nothing. When the keyboard goes, the bar gives back what it had, so that erased words cannot show for a moment when it comes again.
- The first tap on an emoji for a word leaves a mark, and the second one the line `e`.

**Learning from a dictation.** If the keyboard dictates itself, `spoken.txt` is a file of the keyboard like `typed.txt`. `HostSession` gives the text to `MemoryKeeper`, `TypedMemory.learn(spoken:)` counts it, and the words are saved together with those from the keys. The app only reads the file, and takes nothing out of it. The rest of this paragraph is about the app as host, but what may be counted, and when, is the same. `HostSession` gives a text to the app (`learn`) once its receipt shows delivery, `mayLearn` is true and **the file is deleted**. So learning never delays a deletion and never needs a mark of what was counted last: a text that is still on the disk was not counted, and one that was counted is gone. A text of one word teaches nothing, as with the keys. Then the app reads the files, counts (`DictationLearner`), writes `spoken.txt`, raises `revision` and posts the signal (`MemoryHost.write(spoken:)`). `MemoryLibrary` does this away from the main thread, one text after the other, and only while the options are the ones it began with. What was thrown away, has failed or has expired is never counted. Speech recognition invents spellings, so a word that is in no list, was never typed and was not confirmed is not offered. After three uses the page asks about it.

**What the bar makes of it** (`LearnedWords`, `WordSuggester`):

- The word list and what was learned each say how likely a word is, and both are added. What was learned has a share of 0.5 x N / (N + 400) after N words, so it says little at first and never more than the list. What usually follows the last word counts three times as much as how often a word is used. A use is worth half after 30,000 more words. A dictated word counts like a typed one.
- A learned word is never called a mistake, and its correction stands at the side. A spelling that the user has corrected on the page is one, and the right one is offered for it. A slip can be learned too: for each thousand words, those go that are one letter away from a word used 20 times as often, unless a list knows them, the user took them from the bar, or they are written with a capital.
- While the bar is quiet, because the user writes another language, the learned words are the only help. They still count as strangers: the question there is only whether this is English.
- The rest of a phrase takes the right place, after two of its words, or after one if the user has added it. It has to have come three times, and in half of the cases. An emoji keeps the place.
- **Nothing that was learned is ever written by itself.**

**On, off and erase.** `MemoryHost` decides for the app.

- **A generation is a folder, and only the app makes it.** The app publishes the new generation, makes its folder, and then deletes the others, in this order. A keyboard that saves late finds no folder and gives up.
- **A switch keeps the generation.** Off means that nothing is used and nothing is added. The app asks whether to erase as well.
- **`revision`** goes up with each switch and each file that the app writes. The keyboard reads again when it changes, and whenever it appears.
- **Each visit of the app** carries out the last choice again: it publishes, makes the folder, marks it as left out of backups and deletes what is retired. Two visits in a row change nothing. If nobody has chosen, it is on. Demo mode (Debug builds only) tells the keyboard "off" with the revision of the choice, so the next visit without it goes back to the choice.

### 5.9 When the keyboard is the host

`DictationHost` (in `EzraDictation`) does for the keyboard what `AppServices` does for the app: `HostSession` says what is true, and it carries that out. `DictationClient` follows it as it follows the app. Its files are in the keyboard's own container, where the app cannot look:

```
<keyboard's own folder>/dictation/intent.json, receipts/, meter.bin, status.json, results/    as in 5.2
<keyboard's own folder>/dictation/request.json                                               what `DictationClient` remembers
<keyboard's own folder>/dictation/sounds/<requestId>.pcm and .tried                          the saved recording, as in 5.2
```

Only these things are different:

| | With the app as host | With the keyboard as host |
|---|---|---|
| Signals | Darwin notifications, which can be lost | Two calls in the same process. The client posts and the host hears it at once (`receive`). The host's news come back a moment later, never in the middle of what the client does |
| Choices | The app writes them into `status.json` | The host reads the app's `status.json` when the keyboard appears and at each signal, and copies them into its own (`HostSession.follow`). If the file cannot be read, the last choices stay |
| Two keyboards | One host, and any number of clients | Each process has a host. The last one that appeared is in charge: its `hostLaunchId` is in the status. The others see that before they write (`isInCharge`), and stop without a word. Their recording is on the disk, and the one in charge finds it. One that still records writes what it has heard and ends, within a tenth of a second. The one in charge reads the file until it has not grown for a second (`stillness`). Only the one in charge follows what the app says |
| A saved recording | Its text is written when the user taps "Get the text", or opens the app | Its text is written as soon as a keyboard appears and a model is there. Nobody has to ask. If writing it has ended a keyboard on the screen once (`.tried`), or loading the model twice in a row (`ModelRecord`), only a tap starts it again. A keyboard that leaves the screen takes its mark away |
| The keyboard leaves the screen in a recording | The app goes on recording | After 2 seconds the recording ends as if it had been cut off, because nobody can see any more that the microphone is on. iOS gives the keyboard some seconds more (`ExtraTime`), in which the text is written if they suffice. If not, the next keyboard writes it |
| No microphone | The app shows why | `failed` with `microphoneDenied`, `microphoneInUse`, `microphoneBlocked` or `microphoneSilent`. The sheet says the reason in one sentence and offers "Try again". Nothing opens |

What the next keyboard finds, on top of the table in 5.5. The tests are `DictationHostTests`:

| What happens | What is there | Result |
|---|---|---|
| iOS ends the keyboard while it records | The recording up to the last tenth of a second, and `recording` in the status of a process that is gone | The next keyboard writes the text and offers it: by itself into the same field, and otherwise as "Insert" |
| iOS ends the keyboard while it writes | The recording, and `transcribing` | The same. If that was already the second try, "Get the text" |
| iOS ends the keyboard after the result, before the receipt | The result | Inserted or offered, once |
| iOS keeps a keyboard paused in another app, and it wakes up later | A status with another `hostLaunchId` | It writes nothing any more. The next time it appears, it is in charge again |
| The model is gone or cannot be loaded | The recording | It stays, for a day after the last word. The sheet says that the app has to download a model, and the text is written as soon as one is there |
| The user goes to another app while a keyboard writes, and comes back | The recording, and a run that has been cancelled | When that run has ended, the same keyboard starts anew |
| iOS pauses a keyboard between its look at who is in charge and its write | Two writers for one moment | The one hole that is left. Without a lock across processes, a text could then be offered a second time. The time between the two is far below a millisecond |
| The page of the microphone dies, or gives nothing for 3 seconds | What was recorded until then | The end of the recording, as with a call. What was said is written |
| The microphone gives nothing but zeros at the start | Nothing | The sheet never says that it listens. After 4 seconds it says that the microphone gives no sound |

A text or recording that still waits in the App Group from a build that dictated through the app is written by the app, which shows the text on its home page with a button that copies it.

## 6. Flows

A dictation is section 6.4. Sections 6.1 and 6.2 are the way through the app, which is switched off (section 1). What they say about cuts, chunks and live words is true for both, because both use `DictationRecorder` and `DictationProcessor`.

### 6.1 Warm session

1. The host starts the microphone in the foreground and starts the Live Activity. A dictation does this, and so does Start session on the app's Setup page, which Customize leads to.
2. Audio flows all the time. A capture flag decides whether it is kept (`WarmSource`).
3. The user taps the mic in the keyboard, and the host sets the flag. From here on, each piece is also in a file, so that the dictation outlives the host (section 5.2).
4. The host transcribes finished chunks at pauses while recording continues, so little work is left after stop.
5. The user stops. The host transcribes the rest, joins and formats the text, writes one result, and deletes the recording.
6. The keyboard inserts it.

The microphone stays on until transcription ends. If it stopped earlier, iOS could suspend the host in the middle.

**A recording that is cut off is an early end, not a failure.** `DictationRecorder` returns what it has with `Recording.End.cutOff`, and the host goes on as after a tap on the tick. Nothing says why it was cut, because iOS does not always tell.

- **With a notice:** a call, Siri, another app, or a headset that came or went (`InterruptionNotices`). iOS 27 has a new notice (`didBecomeInactive`) and still sends the old one. The first one counts. The new one also comes when the host itself turns the microphone off, and that is no interruption. The host asks iOS not to interrupt it for a call that only shows as a banner (`setPrefersNoInterruptionsFromSystemAlerts`). iOS may refuse, and a call that fills the screen or is accepted interrupts anyway.
- **Without one:** `MicrophonePipe` takes the time of each buffer in the audio tap, with a clock that also runs while iOS pauses the host. No buffer for 3 seconds ends the recording and the session. A tap that delivers to a slow reader is not a dead microphone, and what waits for the reader is read first.
- **Zeros never end a recording.** A muted headset may send them **(unproven)**. After 3 seconds of nothing else, the host stops writing the loudness (`meter.bin`) until sound comes back.
- **Background time:** without a microphone, iOS pauses the host within seconds. So the host asks for background time when a recording starts, and for a new one when it ends, before it gives the old one back. iOS gives about 30 seconds. Whether it lets the model run in that time without a microphone is **(unproven)**. If not, the text waits until the user opens Ezra, as below under "In the background".
- **Heat and Low Power Mode** slow down or end only the drafts of live words. Recording and transcribing go on.

**Session end:** `min(lastUse + timeout, start + 60 minutes)`, in `SessionPolicy`. The default timeout is 1 minute (`SessionTimeout.standard`); the user can choose 3, 5 or 15 minutes, 1 hour or Off. Off means that the microphone stops with each dictation. A use is the start or the end of a dictation. A dictation running at the cap finishes first, but the microphone is off 10 minutes after the cap whatever happens, so a transcription that hangs cannot keep it on. `WarmSession` takes its clock as a parameter, and the tests move it by hand.

**Chunks:** `SpeechChunker` cuts in the middle of the first half second of quiet after 15 seconds. Without a pause it cuts at 28 seconds, at the quietest place of the last 5, because Whisper hears 30 seconds at a time. "Quiet" is 20 dB below the loudest moment so far. Every sample is in exactly one chunk, so nothing is transcribed twice and joining needs no matching of words. A chunk 30 dB below the loudest moment is skipped, because Whisper invents sentences for silence. The spoken commands, glossary and filler rules run on the joined text. Both thresholds are guesses until someone tests them with real speech in real rooms **(unproven)**. If one chunk fails, the whole dictation fails, because half a text would look complete.

**Live words:** while the user speaks, the model also transcribes the audio that still waits for its cut, about once a second. Each of these runs is a draft. `LiveText` puts the words of the drafts and the finished chunks together, the app sends them to the keyboard (`words` in section 5.2), and the listening sheet shows them. [How they look](docs/UX_AND_QOL.md#live-words) is decided in the keyboard's half, in `EzraFormatting/LiveWords.swift`. The switch "Live words" in Customize (`AppSettings.showsLiveWords`) is on at first. With it off, a dictation makes no drafts. The words of drafts of up to 14 seconds were [1.6 to 1.9 seconds behind the voice](docs/device-runs/2026-12-24-live-words-speed.md) on an iPhone 12 Pro Max. In [five minutes behind another app](docs/device-runs/2026-12-25-five-minutes.md) it was seriously hot after a good minute, and they were 3.7 seconds behind. Battery is **(unproven)**.

- **The final text comes first.** A chunk or the tick cancels a running draft and waits until it has let go of the model, which takes one step of the model. No draft starts while a chunk waits or after the tick. Nothing waits for whoever shows the words.
- **A draft cannot change the final text.** It gets a copy of the waiting audio, and its words go to `Drafts.show`, never into the result. Its errors and its cancellation end inside `DraftRunner`.
- **Pieces:** all of the waiting audio can be 28 seconds long, and a draft of that is too slow. So a second `SpeechChunker` cuts the same audio for the drafts only, at pauses of 0.3 seconds after 5 seconds and after 10 seconds at the latest. A piece that is complete gets one last draft, and its words stay. Only the open piece is drafted again and again. The pieces start again at each cut of the final text, because a cut without a pause can lie up to 5 seconds back.
- **A draft needs at least one second of new audio**, and the model then rests for half the time that the draft took. On a warm or hot iPhone it rests for twice that time (`DraftPace`), except after the last draft of a piece: the newest words wait already. Quiet audio is skipped, by the same rule as for chunks.
- **What `LiveText` promises:** the text never shows less of the recording than a moment before. A finished chunk replaces its drafts together with the next draft, or within a second if nobody speaks. A draft without words changes nothing. The oldest chunks go once at least 600 finished characters remain without them, so the text has a limit. The app gives it the same formatting as the final text.
- **When the words end:** in Low Power Mode and when the iPhone is critically hot, for the rest of the dictation. `DraftHealth` ends them until the app starts again or another model is chosen: if a draft needed more than 0.3 seconds to stop, because the final text waited for it, or if two in a row failed or took more than 3 seconds, also when they were cancelled then. The words also end if a chunk fails.

**One transcription at a time, also between two dictations:** after X, the model can still be busy with a step. The next dictation records at once, and uses the model only after that (`DictationProcessor.modelIsFree`).

**In the background:** if transcription fails while another app is on screen, the host lets the user finish speaking, turns the microphone off and waits. iOS then pauses it, the keyboard says that Ezra has to be opened, and the text is finished there. Whether iOS allows the Neural Engine in the background at all is question 1 of M0.5.

**Other audio:** the session uses `playAndRecord` with `mixWithOthers`, so that music in other apps goes on. The recording category would silence it for the whole session. What this does to the sound of the recording is **(unproven)**.

**Live Activity:** it shows a countdown, or the time of the running dictation, and Stop. If the user turned Live Activities off or iOS refuses one, the session works the same, and the app shows its state. Its stale date is the end of the session, so an activity that a crash leaves behind says "Session ended" by itself. The next launch removes it.

### 6.2 Handoff

1. The keyboard writes the intent and opens `<scheme>://dictate?id=<requestId>`.
2. The host comes to the foreground, checks the intent against the ID, starts recording and starts a session. An ID that does not match a current intent starts nothing, because any app can open this URL.
3. The user swipes back and stops from the keyboard, or stops in the host.
4. The keyboard inserts the text or shows the chip.

**"Get the text" opens the host in the same way,** if it does not answer. The host needs no microphone for it, and shows how much of the text is written. It also starts a session, if the user has not switched sessions off and iOS allows the microphone: the work goes on after the swipe back, and the rest can be said as a new dictation. Each finished chunk is a use of that session. If the user opened Ezra by its icon, it writes the text too, but the microphone stays off. If iOS first has to prepare the model for minutes, nothing waits for it: the page says so, and the host starts by itself once the model is ready.

**Closing the page only hides it.** A dictation goes on. "Throw away" is a button of its own, and takes two taps.

`EzraFeatureFlags.coldHandoffEnabled` is one constant in `EzraIPC`. When it is false, no code path opens the host, and the keyboard asks the user to open Ezra instead. The only way to open the app is `HostLauncher`, which accepts nothing but a `HandoffLink`, and no `HandoffLink` can be made while the flag is off. A test walks through every state with the flag off, and `check-boundaries.sh` allows opening links only in `HostLauncher.swift`.

**Open problem.** The keyboard is UIKit only, and the commonly recommended way to open an app from a keyboard is a SwiftUI `Link`. UIKit has no equivalent control. The candidates are `extensionContext.open`, which Apple documents for other extension types, and `UIApplication.open` reached through the responder chain. `HostLauncher` tries them in this order. In the iOS 27.2 Simulator the app opens; phones and App Review are **(unproven)**, and M0.5 tests them. If only `Link` works, maintainers must choose between one small SwiftUI exception and switching off the flag.

### 6.3 Setup

Speech model, microphone, keyboard with Full Access, first dictation. The model downloads and is prepared while the user does the rest. `EzraSetup` holds the order of the pages, what counts as done, and the way through Settings for each iOS version, so that all of it is tested without a phone. It changes nothing between the app and the keyboard: the app reads `keyboard-seen.json`, which the keyboard writes each time it opens. See [onboarding](docs/UX_AND_QOL.md#onboarding).

### 6.4 A dictation in the keyboard

1. **The keyboard appears.** After 0.6 seconds it loads the hidden page of the microphone, so that the keys come first. The microphone stays off. If Core ML has not prepared the model since the last installation, the keyboard does that now. It takes about a minute, and the user can type meanwhile.
2. **The user taps the microphone.** The page asks for the microphone and gets it without a question, because the user has allowed it in the app. The model is loaded at the same time, in about half a second. The sheet says that it listens when the first sound is there that is not silence.
3. **The page sends its sound,** 16 kHz and a tenth of a second at a time. Each piece is written to the file, then its loudness, and then it goes to the model. The model writes complete chunks and drafts while the user speaks, as in 6.1.
4. **The user taps the check mark.** The page sends what it still has and lets go of the microphone. The keyboard writes the rest, formats the text, deletes the recording and types the text.
5. **Afterwards** the model stays for 20 seconds, for the next dictation, and then goes. It also goes in a pause of 20 seconds in a dictation. With live words it is back half a second later, and otherwise with the next piece of speech. The page goes when the keyboard does, or when the emoji need the memory.

There is no session: the microphone is on from the tap to the check mark, and at no other time. So the first word can be lost if the user speaks before the sheet says that it listens. On an iPhone 12 Pro Max that takes 0.4 to 0.7 seconds.

If the model is still being prepared when the user taps, the recording starts all the same, and the text comes when the model is ready.

## 7. Models

### 7.1 Tiers

These are starting points. M1 replaces them with measurements.

| Device | Default | Fallback | Optional |
|---|---|---|---|
| 4 GB: iPhone 12, 12 mini, 13, 13 mini, SE (3rd generation) | `small.en`, unless M1 measurements favour `small.en_217MB` | `base.en` | Multilingual `small` or `base` |
| A14 with 6 GB: iPhone 12 Pro, 12 Pro Max | `small.en` | `base.en` | Multilingual `small` |
| A15 or newer with 6 GB: iPhone 13 Pro, 14, 14 Pro, 15 and variants | `small.en` | `base.en` | Multilingual `small` |
| 8 GB or more: iPhone 15 Pro, 16 and later | `small.en` | `base.en` | `large-v3-v20240930_626MB`, multilingual `small` |
| Older than A14 (can install iOS 18, not tested) | `base.en` | `tiny.en` | None |

- English is the default. Multilingual models are optional downloads. The `large-v3` model is multilingual, and Ezra sets it to English unless the user chooses another language.
- Choose by chip and memory together. An iPhone 12 Pro has 6 GB, but [Argmax's device table](https://huggingface.co/argmaxinc/whisperkit-coreml/blob/main/config.json) lists nothing above `small` for its A14.
- `physicalMemory` reads lower than the advertised size, so compare against ranges: under 5 GiB, 5 to 7 GiB, and above 7 GiB.
- Argmax's own default for A14 is `base`. The 217 MB variant is not in its A14 list, so it needs proof.

| Model | Download |
|---|---|
| `tiny.en` | 79 MB |
| `base.en` | 149 MB |
| `small.en_217MB` (not in the manifest yet) | 218 MB |
| `small.en`, `small` | 489 MB |
| `large-v3-v20240930_626MB` | 629 MB |

Sizes include the tokenizer. OpenAI's `v20240930` release of `large-v3` is the one it calls "turbo".

### 7.2 Loading guard

The host prepares a model only in the foreground: after a download, and again after an update of iOS or of the app.

1. Check `os_proc_available_memory()` against the model's expected peak. Until M1 has measured peaks, the estimate is three times the size of the weights.
2. Write a marker file with the model, iOS version and app build.
3. Load with `prewarm`, which prepares one part at a time to lower the peak.
4. Delete the marker when the load succeeds or returns an error.

If the marker is still there at launch, the last load ended the process. Ezra does not repeat it. It switches to a smaller model if one is installed, or offers to download one, and explains why. The user can also retry, because any other crash during a load leaves the same marker. While the app is not on screen, the marker is set aside: iOS then ends the app for other reasons too, such as a change of Full Access in Settings.

A warm session never triggers a first load.

After a load succeeds, the host saves the model, the iOS version and the folder iOS installed the app in, which is a new one after each update. If one of them differs at the next load, Core ML has to prepare the model again, which can take minutes. Until that is done the host reports that no model is ready, so no dictation starts. After an iOS update it also compares every file with its hash first.

iOS can start the host before the first unlock after a restart, when its files are still closed. The host then reads the settings and the glossary again when it comes to the screen, and never writes over a glossary it could not read.

### 7.3 Manifest and offline use

The repository contains a manifest for each model:

- the Hugging Face repository and exact commit, for the model and for the tokenizer;
- every file with its size and SHA-256.

The tokenizer comes from a different repository from the model:

| Model | Tokenizer repository |
|---|---|
| `base.en`, `base` | `openai/whisper-base.en`, `openai/whisper-base` |
| `small.en`, `small` and compressed variants | `openai/whisper-small.en`, `openai/whisper-small` |
| `large-v3-v20240930_626MB` | `openai/whisper-large-v3` |

The manifest includes `tokenizer.json`, `tokenizer_config.json` and the repository's `config.json`. Keep them in their own folder, passed as `tokenizerFolder`, because the model folder has a different `config.json`.

Hugging Face publishes SHA-256 only for large files. `scripts/update-model-manifest.py` downloads the rest once, computes their hashes and writes the manifest. A maintainer reviews the result.

At run time:

- The host downloads with a background `URLSession`, verifies every file, then moves the finished model into place.
- WhisperKit gets `modelFolder`, `tokenizerFolder` and `download: false`.
- **Before each load, the host checks the tokenizer files against their hashes.** This matters because WhisperKit goes to the network when a local tokenizer fails to load. If the check fails, Ezra stops and offers a repair download.
- Before a download, the host checks that the missing files fit, with 500 MB to spare. If not, it writes nothing and says how much to free.
- Models are excluded from backup.

### 7.4 Memory budget

| Process | Budget |
|---|---|
| Keyboard | Under 30 MB steady, under 45 MB peak, without a dictation. Under 60 MB with one, and under 70 for a moment, of the 77 MB that iOS allows. Rules are in [UX](docs/UX_AND_QOL.md#keyboard-memory-rules). |
| Host, first load | Under 75% of the memory available at launch |
| Host, session | Measured in M1. On a memory warning, unload the model unless a dictation is running. |

### 7.5 Engine protocol

```swift
public protocol SpeechEngine: Sendable {
    func prepare(_ model: InstalledModel) async throws
    func transcribe(_ audio: PCM16kMono, options: TranscriptionOptions) async throws -> Transcript
    func unload() async
}
```

Cancelling the task cancels the work, and the call returns once the model has stopped. Callers never transcribe twice at once. No WhisperKit type appears in the protocol.

`TranscriptionOptions.isDraft` asks for one short attempt that the final text replaces. What it means is up to the engine. For WhisperKit it is three settings: no timestamps, no repeats of a weak result, and at most ten tokens plus eight for each second of audio. Everything else is as for the final text, and `OfflineConfigurationTests` holds both to that.

If a 4 GB phone runs out of memory, try these in order:

1. A smaller or compressed WhisperKit model.
2. WhisperKit on the CPU only.
3. whisper.cpp.

whisper.cpp comes last because its Metal path [cannot run in the background](https://github.com/ggml-org/whisper.cpp/issues/3531). It would run on the CPU, or use a Core ML encoder with the same iOS 27 rule.

### 7.6 An engine for the keyboard

`EzraWhisper` runs the same model files as WhisperKit in a fraction of the memory. `SpeechModel` in the keyboard owns it.

iOS ends a keyboard that uses more than 77 MB on an iPhone 12 to 15. The weights do not count, because they belong to the Neural Engine. What counts with WhisperKit is the rest: a word table of 10 MB, a third model for the sound with 11 MB, and memory that grows with every token, because Core ML's answers are read outside a release pool. On an iPhone 12 Pro Max, iOS ended the keyboard at the second sentence. `EzraWhisper` stayed at [44 to 52 MB](docs/device-runs/2026-12-25-whisper-in-the-keyboard.md), and reached 66 MB for a moment after the emoji page had been open.

- **Sound:** `SoundFeatures` computes what the third model would, with Accelerate and in small blocks. The tests hold it to OpenAI's formula.
- **Words:** `english.words` is read from the disk, a few bytes at a time. `scripts/update-whisper-words.py` makes it from the tokenizer.
- **Decoder:** all of its memory is made once, and each token has a release pool of its own.
- **Rules:** those of WhisperKit for times, silence, repeated text and the next window, in `Writer` and `Cut`. There are two differences: a part never ends before it began, and scores that are not numbers are an error instead of a text. The tests put a script in the place of the model.
- **English only.** Another model is refused when it is loaded. So the app offers only English models while the keyboard dictates itself.
- **One thread at a time, and one model.** `SpeechModel` is an actor with a queue of its own, and does one thing after the other. There is one for the whole process, because iOS can make a second keyboard in it while the first one still writes.
- **The first preparation** is done one half of the model at a time (`Whisper.prepare`), which needs less memory than to load it. `ModelRecord` remembers for which installation and which iOS it is done, and how often in a row loading a model has begun and not ended. After two, only a tap of the user starts the next one: perhaps the model is what ends the keyboard. If the keyboard leaves the screen in the middle, that does not count.

## 8. Concurrency and audio

- Swift 6 language mode in every target and package. The app and keyboard use main-actor isolation by default; packages do not.
- One actor in `EzraWhisperKit` owns the WhisperKit object. That file may use `@preconcurrency import WhisperKit`. `@unchecked Sendable` is not allowed anywhere else.
- The audio tap runs on an audio thread. Create its closure in a `nonisolated` function, because a closure that inherits the main actor can crash there. It must not start a task for each buffer.
- The recording is written to its file on the task that records. The audio tap only hands over a copy, and nothing slow runs on the main actor.
- The capture flag and pre-roll buffer sit behind a `Mutex` from the `Synchronization` module, held for a short copy only.
- Darwin callbacks go into an `AsyncStream<Void>` that keeps only the newest value.
- iOS replaces what `textDocumentProxy` and `needsInputModeSwitchKey` know on a thread of its own, between `textWillChange` and `textDidChange`. Reading either in that gap ended the keyboard once on an iPhone (iOS 27.3.1), and work that waited for the main thread runs exactly there. So one accessor for each, `field` and `needsGlobe` in the keyboard, waits up to 3 milliseconds for iOS to finish, and `check-boundaries.sh` allows no other use. `FieldArrival` holds the rule.
- Audio is converted to 16 kHz mono Float32.
- An interruption, a change of the audio hardware or 3 seconds without a buffer end the session. A recording that runs keeps what it has (section 6.1). The user starts the next session, because iOS may not allow the microphone to start in the background.

## 9. Checks and CI

Trust is built in four layers: architecture, static checks, real verification, then prose. A rule belongs in the lowest layer that can hold it.

### 9.1 Static checks

`scripts/verify.sh` is the single entry point, on a Mac and in CI.

| Step | Fails when |
|---|---|
| `swift format lint --strict` | Code is not formatted. The tool comes with Xcode 27.3; nothing to install. |
| `swift test` in `EzraKit`, `EzraWhisper` and `EzraWhisperKit` | A unit test fails |
| `check-boundaries.sh` | `EzraKit` or `EzraWhisper` declares an external package. `EzraWhisper` imports anything but `Accelerate`, `CoreML` and `Foundation`, writes a file or logs. The keyboard imports anything except `UIKit`, `Foundation`, `Synchronization`, `os`, `EzraIPC` and `EzraFormatting` (and `AVFAudio` in `MicrophoneTest.swift` only, `ImageIO` in `ClipboardThumbnail.swift` only, `CoreHaptics` in `KeyTaps.swift` only, WebKit in `WebMicrophone.swift` only, `EzraWhisper` in `SpeechModel.swift` only, and `EzraAudio` and `EzraDictation` where a dictation needs them). What hears stores or logs something, or a dictation logs something. The page of the microphone may reach an address or show anything but its own text. The keyboard opens a link outside `HostLauncher.swift`, chooses its own light or dark mode, uses the glossary or formatter outside `OwnDictation.swift`, names `UIPasteboard` outside `Pasteboard.swift`, or asks iOS for the field anywhere but in the one place that waits for it. The app names a type that can read the clipboard history, or reads iOS's clipboard. A file of the clipboard writes to a log, or writes to the disk without complete file protection. The file that saves recordings writes to a log, or loses its protection or its mark against backups, or the app puts recordings into another folder. The Live Activity imports anything except Apple's interface frameworks, links a package, or has a text field in its attributes. WhisperKit is imported outside `EzraWhisperKit`. `URLSession` or a web address appears outside `ModelDownloader.swift` and its tests. Code outside `EzraWhisperKit` relaxes a concurrency check. |
| `check-promises.sh` | A text says again that a recording is never in a file. That was the promise before recordings were saved |
| `check-colors.sh` | A colour of the keyboard's `Theme`, or a way of making a colour in `Design`, crashes when iOS asks for it off the main thread. A way of making a colour gives the same one in light and dark mode. Code outside `PaletteColors.swift` makes a colour that follows light and dark mode |
| `check-identity.sh` | A value from `AppIdentity.xcconfig` appears in another source file, or a build with a different bundle ID base leaves an old value in the built products |
| `xcodegen generate` and two Release builds, for the Simulator and for an iPhone | The project does not build without signing. The checks below look at the app for an iPhone, because it is the one that ships |
| `check-frameworks.sh` | The app contains a framework or library, or links one that is not part of iOS |
| `check-live-activity-binary.sh` | The Live Activity links an audio, Core ML or network framework or contains code of our packages, or the app does not declare Live Activities and exactly the `audio` background mode |
| `check-privacy.sh` | The app or an extension has no privacy manifest, the manifest declares tracking or collected data, or it does not match the required-reason APIs in the binary. A framework inside the app would count as the app |
| `check-iphone-only.sh` | The app or an extension also claims to run on iPad |
| `update-strings.sh --check` | A text in the code is missing from its `Localizable.xcstrings`. Run it without `--check` to update them |
| `check-keyboard-binary.sh` | The keyboard links Speech, SwiftUI or a network framework, or contains code of WhisperKit, `EzraInference` or `EzraMemory` |

The binary check uses a Release build, because Debug builds move code into a separate library. It uses both `otool -L` for frameworks and `nm` for symbols, because Swift packages are linked statically and do not show in `otool`.

### 9.2 CI

```yaml
name: ci
on:
  pull_request:
  push:
    branches: [main]
permissions:
  contents: read
concurrency:
  group: ci-${{ github.ref }}
  cancel-in-progress: true
jobs:
  already-passed: ...   # after a merge, on Linux: scripts/already-passed.sh
  verify:
    needs: already-passed
    if: ${{ !cancelled() && needs.already-passed.outputs.answer != 'yes' }}
    runs-on: xcode-27
    timeout-minutes: 30
    env:
      DEVELOPER_DIR: /Applications/Xcode_27.2.app/Contents/Developer
    steps:
      - uses: actions/checkout@<full commit SHA>
      - run: scripts/install-xcodegen.sh   # version 2.49.1, checksum verified
      - run: scripts/verify.sh
```

- On a pull request, `verify` notes which files it tests, as an artifact named after their git tree. After a merge it is skipped when such a run already passed on exactly the same files, which is the case when `main` has not moved since that run. Any doubt means that it runs, and runs of forks do not count.
- CI uses no secrets and only GitHub-hosted runners. A self-hosted runner on a public repository would run code from any fork.
- A second workflow, `ui-tests`, runs `scripts/ui-tests.sh` on the same image. It starts by hand for a branch (`gh workflow run ui-tests.yml --ref <branch>`, with `-f tests="..."` for some of them) and by itself only when the workflow or its scripts change. `scripts/ui-test-parts.sh` deals the tests out to as many as four machines, because all of them take about three hours on one. It is not a required check, because it takes much longer than `verify`. It keeps the results, with the screenshots that the tests take, for 7 days. The tests run there and not on a developer's Mac, where a Simulator beside other work needs too much memory.
- The `xcode-27` image has only iOS 27 Simulators. M1 adds a job on `macos-15`, which has iOS 18 Simulators, to test the oldest version we support. That image has Xcode 26, so the code must also build there.

### 9.3 Real verification

Unit tests cover the contract, formatter, insertion, session policy, load guard and manifest checks. `scripts/ui-tests.sh` covers the keyboard, the handoff and the glossary in the Simulator, with made-up speech. Memory, haptics, the Neural Engine, background work and the handoff need a physical iPhone. The [feature map](docs/FEATURE_MAP.md) shows which features have which proof.

## 10. Milestones

M0 scaffold, M0.5 hardware validation, M1 Whisper in the app, M2 keyboard and IPC, M3 warm session, M4 release quality. M0.5 was planned as a gate before M1. On 23 December 2026 the maintainers chose to build M1 to M4 against the Simulator first. The risk is that a failed M0.5 question, such as background use of the Neural Engine, forces a redesign of finished work. M0.5 still blocks a release. Criteria are in [milestones](docs/MILESTONES.md).

## 11. Risks

| Risk | Response |
|---|---|
| iOS or App Review closes the way of the hidden web page | `dictatesInKeyboard` off: the way through the app is in the code and tested. Then 4.4.1 and the background microphone count again, see below |
| The keyboard needs more memory than iOS allows, on a phone that nobody has measured | The recording is on the disk before the model hears it, and the next keyboard writes it. If that ends the keyboard too, only a tap tries again, and the user can choose a smaller model in the app |
| The first dictation after each update waits for a minute | The preparation starts when the keyboard appears. A tap records at once, and the text comes later |
| Background Neural Engine work fails or is refused | M0.5 question 1; CPU fallback; redesign before M1 if that is too slow |
| First load is killed on 4 GB phones | Loading guard, smaller model, M0.5 question 3 |
| App Review rejects the handoff under 4.4.1 | `coldHandoffEnabled` off; the warm session still works from the app |
| App Review questions the background microphone | Started by the user, Live Activity with Stop, time limits, [review notes](docs/APP_REVIEW_NOTES.md) |
| No public way to open the app from a UIKit keyboard | M0.5 question 5; flag off, or a maintainer decision on `Link` |
| iOS closes the host while other apps run | Probe and acknowledgement detect it; handoff restarts it |
| Text goes into the wrong field | Field check, then the chip |
| Full Access worries users | Plain explanation, no keyboard network code, checked by script |
| A name conflict forces a rename | One identity file |
| The clipboard history keeps a password, because most password apps do not mark their copies | Off until the user turns it on, after a text that says so. Until the user has told iOS not to ask, a copy is read only when the user opens the clipboard. In a private field none is read by itself. Erased after 24 hours, or the time that the user has chosen |
| The clipboard history brings back what was erased, or outlives its time | One file for each copy, with its time in its name; generations; a crash walk and a test for each step (section 5.5) |
| A model publisher changes or removes files | Pinned commits and hashes; a mirror needs a manifest change only |

## 12. Decisions

| # | Decision | Reason |
|---|---|---|
| 1 | WhisperKit behind `SpeechEngine` | Runs on the Neural Engine, MIT licence |
| 2 | XcodeGen, with no committed `.xcodeproj` | Readable project file, no merge conflicts |
| 3 | iOS 18.0 minimum | Runs on every target phone; provides `Mutex` |
| 4 | `EzraKit` in one package, the engine in its own (`EzraWhisperKit`) | The keyboard cannot reach inference code |
| 5 | UIKit only in the keyboard | Protects the memory budget |
| 6 | One writer per IPC file, with receipts | No lost or repeated insertions from shared writes |
| 7 | Handoff behind one flag | A review rejection does not force a redesign |
| 8 | 1 minute since last use, 60-minute cap | A forgotten session always ends. The default was 15 minutes at first. In a test on an iPhone the orange dot then stayed on long after the dictation, and looked like a fault |
| 9 | English first, multilingual optional | Better accuracy per megabyte for the main use |
| 10 | Models from Hugging Face at pinned commits | No hosting cost, and files can be verified |
| 11 | Glossary by replacement | Predictable; avoids prompt bugs in WhisperKit |
| 12 | M0 before the hardware gate | Scaffolding does not depend on the device results |
| 13 | MIT licence | Matches WhisperKit |
| 14 | Build M1 to M4 before M0.5 | No test iPhone yet; every device result stays marked as unproven |
| 15 | `small.en` for every phone from the iPhone 12 on; the large model is optional from 8 GB | One default to measure and support |
| 16 | llama.cpp for language models: taken out on 25 December 2026, with its test page | A small word list that learns does better for typing, costs almost no memory and works in the keyboard itself. The code is in the history |
| 17 | Measure a language model on an iPhone before building on it: no longer needed, see 16 | The answer came from research on typing, before any phone had to be measured |
| 18 | Off until the user turns the clipboard history on, 50 copies, 24 hours each unless the user chooses 1 hour or 7 days, and 20 pinned ones without a time | It holds passwords, addresses and private messages. The time protects more than the number |
| 19 | One file for each copy, with its time in its name, and no list or database | Nothing is ever rewritten, so no process can wipe or revive what another one did, and the app can erase on time without opening a copy |
| 20 | A generation of the clipboard history has an order, and not only a UUID | iOS can pause a keyboard at any point. One that goes on with old news must not erase a newer history |
| 21 | The recording of a running dictation is in a protected file, and for at most one day if there is no text yet | iOS can end the app at any moment, and the user goes on speaking. The recording keeps all but the last tenth of a second. The words on the screen are guesses, and always a little behind |
| 22 | Since 25 December 2026 the keyboard dictates by itself. The way through the app stays in the code, switched off. This replaces 7 and 8 | Going to the app and back confused people, and the app could be closed at any time. iOS did not let a keyboard do this before WebKit's microphone worked in one |
| 23 | Without a microphone the keyboard says why, and never opens the app | It is one sentence instead of a journey, and guideline 4.4.1 wants no keyboard that opens apps |
| 24 | An own engine for the keyboard, and WhisperKit in the app only | WhisperKit needs more memory than a keyboard has. The two read the same model files |
| 25 | One contract for both hosts, in a folder of the keyboard's own | The rules that keep a text from being lost or typed twice are tested, and the keyboard has the same crashes to survive |
