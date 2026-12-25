# Where things stand

Last updated on 25 December 2026, after pull request [#50](https://github.com/DelwoA/ezra/pull/50). Change this page when a build goes out, when an iPhone run settles a question, or when the next step changes. The [feature map](FEATURE_MAP.md) has the proof for each feature, and the [milestones](MILESTONES.md) have the criteria.

## In one minute

- Ezra dictates in the keyboard alone. The app can be closed. This is on `main` and in no TestFlight build yet.
- The newest TestFlight build is 7, for internal testers (`d867b0a`). In that build, the keyboard still opens the app to record.
- **Next step:** try a real voice on an iPhone, with the part "Dictation in the keyboard" of the [release checklist](RELEASE_CHECKLIST.md). Build 8 waits for that.

## On `main` since build 7

| Pull request | What it brings |
|---|---|
| [#47](https://github.com/DelwoA/ezra/pull/47) | The keyboard learns the words of its user, on the iPhone only |
| [#48](https://github.com/DelwoA/ezra/pull/48) | `EzraWhisper`, a speech engine that fits into the 77 MB of a keyboard |
| [#49](https://github.com/DelwoA/ezra/pull/49) | The page Memory shows what was learned, to correct, add and delete |
| [#50](https://github.com/DelwoA/ezra/pull/50) | Recording and writing in the keyboard, and a recording that survives an interruption |

## What an iPhone has shown

All on one iPhone 12 Pro Max with iOS 27.3.1. No run on an iPhone 12, on a newer iPhone, or on iOS 18 or 26 is recorded.

- An experiment with the engine of #48 wrote known sentences correctly inside the keyboard, with 44 to 52 MB of memory. It also recorded a sentence that a Mac said aloud. [Run](device-runs/2026-12-25-whisper-in-the-keyboard.md)
- Typing, suggested words, emoji and the clipboard of build 7 were tested before the upload. [Run](device-runs/2026-12-25-build-7.md)

The finished code of #47, #49 and #50 has not run on an iPhone.

## Limits today

- **No real voice yet.** Calls, the lock button, Bluetooth, Low Power Mode and heat are open too.
- **App Review can refuse the way it records.** The microphone runs in a hidden web page, which Apple does not describe for keyboards. `EzraFeatureFlags.dictatesInKeyboard` switches back to the older way through the app.
- **English only.** Files of a multilingual model from an earlier build stay on the iPhone, and nothing in the app shows them.
- **After an update, Ezra has to be opened once.** The first text can take up to a minute, because iOS prepares the model again.
- **Words spoken before "Listening…" can be missing.**
- **A recording ends about two seconds after the keyboard is left.** The text of it is kept.
- **A dictation that waits from build 7** appears only in the app, with Copy.
- The `audio` background mode and the Live Activity are in the build, but nothing uses them while the keyboard dictates by itself.

Smaller known gaps are under "Risks and follow-ups" in #50.

## Next, in this order

1. [ ] The iPhone check above. Record it in `docs/device-runs/`, and fill in the device cells of the feature map.
2. [ ] If it feels right: look at the design and the App Review risk of the hidden page once more, and decide about the background mode and the Live Activity.
3. [ ] Build 8 for TestFlight. Raise the build number first.
4. [ ] The gaps of #50, and the files of old multilingual models.
5. [ ] Runs on an iPhone 12, on a newer iPhone, and on iOS 18 and 26.
