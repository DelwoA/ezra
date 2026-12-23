# Ezra

Ezra is an open-source iOS keyboard for dictation. It runs a Whisper speech model on the iPhone itself, so your voice never leaves the device. It is built first for dictating prompts to AI tools, and works in any app that accepts custom keyboards.

> **Status: M0 to M4 are built, except onboarding.** The first run on an iPhone [ended in a crash](docs/device-runs/2026-12-23-first-run.md), which is fixed but not yet retested. Everything below works in unit tests or the iOS Simulator. Memory, speed, haptics, the microphone and background work are unproven. There is no public TestFlight or App Store build. See [what needs an iPhone](#what-needs-an-iphone).

## What it does

- Transcribes on the phone with [WhisperKit](https://github.com/argmaxinc/argmax-oss-swift). The network is used only to download a speech model.
- Keeps the microphone ready for a limited time, so you can dictate again without leaving the app you are typing in.
- Is a full QWERTY keyboard first, which also works without Full Access. The orange microphone turns it into a listening view with a waveform, and the text goes where your cursor is.
- Has two modes: Prompt removes "um" and "uh", and Dictation keeps your wording.
- Fixes names and technical terms with a personal glossary.
- Lets you tap to record or hold to talk, moves the cursor when you slide on the space bar, and undoes a dictation with one tap.
- Uses the app only for setup, the speech models and your options.
- Supports VoiceOver, larger text and Reduce Motion. The texts are ready for translation; English is the only language so far.
- Has no account, analytics or telemetry. See the [privacy policy](docs/PRIVACY.md).

Planned support is iOS 18.0 or later. iPhone 12 is the oldest phone we design and test for.

## How it works

An iOS keyboard gets too little memory for a Whisper model and cannot reliably record audio. Ezra splits the work between two processes:

```
 Keyboard extension                         Ezra app
 ------------------                         --------
 mic button, QWERTY, haptics                microphone, Whisper, models, session
        |                                          |
        |-- intent file: "record", "finish" ------>|
        |                                          | records, transcribes, formats
        |<------------- status and result files ---|
        |
 inserts the text
```

The files live in a shared App Group folder, and each file has exactly one writer. Darwin notifications only tell the other side to look again. The first dictation of a session has to open the Ezra app, because iOS does not let an app start the microphone from the background. You then swipe back to where you were typing.

While a session is active, the microphone stays on and iOS shows its orange indicator. Ezra discards the audio unless you are dictating. A session ends 15 minutes after its last use by default, and never lasts longer than 60 minutes. A Live Activity shows the time that is left and has a Stop button.

Read the [architecture document](ARCHITECTURE_AND_PLAN.md) for the full design and the evidence behind it.

## Privacy

Audio stays in memory and is dropped once it is transcribed. Text waits in a private folder until it is inserted. If it is not inserted, it expires after 10 minutes. The keyboard makes no network requests, and the app makes only one kind: the download of the speech model you choose. The app and both extensions ship privacy manifests that declare no tracking and no collected data, and every build is checked against them. The full text is in [PRIVACY.md](docs/PRIVACY.md).

## Build and verify

You need Xcode 27.2 and [XcodeGen](https://github.com/yonaskolb/XcodeGen) 2.49.1. Simulator builds need no Apple Developer account.

```sh
git clone https://github.com/DelwoA/ezra.git
cd ezra
xcodegen generate
scripts/verify.sh
```

`scripts/verify.sh` runs the formatter, the unit tests, the boundary, colour, privacy and text checks, and two Simulator builds: one normal, and one with another name and bundle ID. Set `JOBS=2` to keep a busy Mac usable. CI runs the same script. The first run downloads and compiles WhisperKit, so it takes longer than later ones.

If you add or change a text that users see, run `scripts/update-strings.sh` after a build. It updates the `Localizable.xcstrings` files, and `verify.sh` fails if they are out of date.

`scripts/ui-tests.sh` drives the keyboard and the app in a new Simulator and deletes it afterwards. It adds the keyboard in Settings, types, dictates with made-up speech, and goes from another app to Ezra and back. CI does not run it.

To try the app in the Simulator without a model or a microphone, add the launch argument `--demo`. `--audio <file>` plays a recording to the real engine instead of the microphone. Both exist only in Debug builds.

To run the app, open `Ezra.xcodeproj`, choose the `EzraApp` scheme and an iPhone Simulator, and press Run. Then add the keyboard in Settings, General, Keyboard, Keyboards.

### Run on your iPhone

Create `Config/LocalSigning.xcconfig`. Git ignores this file.

```
DEVELOPMENT_TEAM = YOUR_TEAM_ID
APP_BUNDLE_ID_BASE = com.example.yourname.ezra
```

The second line is needed because a bundle ID can belong to only one developer team. Your team must also be able to use App Groups and, on iOS 27, the Background Inference entitlement.

## What needs an iPhone

The Simulator has no Neural Engine, haptics, memory limits or real background audio. These questions are open until someone answers them on a physical iPhone 12:

- Can Whisper run while Ezra is in the background?
- Do the models fit into 4 GB of memory, and the keyboard into its budget?
- Does the handoff open the app from the keyboard, and does the text land in the right field?
- How good is the transcription with a real microphone, and how fast?
- Does Stop in the Live Activity turn the microphone off, and are the haptics felt?

The steps are in Part 1 of the [release checklist](docs/RELEASE_CHECKLIST.md).

## Rename or fork

`Config/AppIdentity.xcconfig` is the only file that holds the app name, bundle ID, App Group and URL scheme. Change it, run `xcodegen generate`, and every target follows. A check fails the build if one of those values appears in another source file.

## Roadmap

| Milestone | Result | State |
|---|---|---|
| M0 | Project, packages, checks and CI | Done |
| M0.5 | A physical iPhone 12 proves or disproves the risky assumptions | Not started; blocks a release |
| M1 | Whisper runs inside the app | Built; iPhone checks open |
| M2 | The keyboard dictates and types, using the handoff to the app | Built; iPhone checks open |
| M3 | Background session with a Live Activity | Built; iPhone checks open |
| M4 | Accessibility, reliability, privacy and TestFlight | Built, except onboarding and TestFlight; iPhone checks open |

Details: [milestones](docs/MILESTONES.md), [UX](docs/UX_AND_QOL.md), [feature map](docs/FEATURE_MAP.md), [release checklist](docs/RELEASE_CHECKLIST.md).

## Contributing

Read [AGENTS.md](AGENTS.md) first. It is short and applies to people and coding agents alike. Results from physical iPhones are especially useful, since the Simulator cannot show memory limits, haptics or background behaviour.

## License

Ezra is available under the [MIT License](LICENSE). WhisperKit is MIT licensed. Speech models are downloaded from their publishers and keep their own licences.
