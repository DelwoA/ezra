# The same copy has another count in the app than in the keyboard, 24 December 2026

## Setup

- A test build with a log in the app and in the keyboard, which is in no pull request. It holds times and iOS's count (`UIPasteboard.changeCount`), never what was copied. Debug build, driven by UI tests over the cable, with made-up words and the clipboard history switched on for the test only
- iPhone 12 Pro Max (`iPhone13,4`), iOS 27.3.1, Full Access on, Paste from Other Apps as it was. A Mac with Universal Clipboard was in use beside it

## Steps

1. `ClipboardUITests`: copied words in the app's test field and in the search field of Settings, and opened the clipboard in the keyboard.
2. Wrote down the count in the app after each copy that it made itself, and the count in the keyboard at each look.

## Result

| The same copy | In the app | In the keyboard |
|---|---|---|
| First test | 91 | 85 |
| Second test | 93, then 94 | 87, then 88 |
| Third test | 95, then 96 | 89, then 90 |
| Fourth test, after three copies from elsewhere | 100 | 94 |

- The two differed by 6 each time, on this one iPhone. Why 6 is not known, and nothing may count on it. The app was started anew before each test. Whether the keyboard was too is not in the log.
- The build compared them. So it took a copy from the app itself for one from another app, and its quick read for a proof that iOS does not ask. From then on it read new copies by itself.

## Surprises

- That is how it came out: iOS asked whether "Ezra" may paste from a Mac, although nobody had tapped anything. The word had been copied on the Mac.
- In the Simulator both counts are equal, so every test there passed.
- After the app in front had been ended, what was left of the old keyboard went on looking for a while.

## After the fix

The app now sends a number of its own instead of iOS's count, and the keyboard only looks whether it has changed. The same tests ran again with that build, one hour later:

- The wrong conclusion of the build before was still in `state.json`. So iOS asked once more for a copy that nobody had tapped for. The question covered the keys for 12 seconds, that read gave nothing, and the keyboard then took the conclusion back, as it should.
- After that, no copy was read before the user opened the clipboard or tapped the offer. Each copy from the app itself was read in 6 to 34 ms, and none passed for a proof.
- Twice, what was left of a keyboard found that its controller was gone, and stopped.
- Then a word was copied in Settings. The keyboard saw it at once, read nothing until the clipboard was opened, and waited 4.4 seconds for the answer to the question of iOS.
