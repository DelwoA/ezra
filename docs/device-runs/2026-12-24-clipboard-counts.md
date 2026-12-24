# iOS counts copies for the app and the keyboard on their own, 24 December 2026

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
| Fourth test, after four copies from elsewhere | 100 | 94 |

- The two always differed by 6, also after both had started anew. Why 6 is not known, and nothing may count on it.
- The build compared them. So it took a copy from the app itself for one from another app, and its quick read for a proof that iOS does not ask. From then on it read new copies by itself.

## Surprises

- That is how it came out: iOS asked "Ezra" would like to paste from "a Mac" although nobody had tapped anything. The word had been copied on the Mac.
- In the Simulator both counts are equal, so every test there passed.

The keyboard now only looks whether the app's number has changed. The tests give the app another number than the keyboard, as an iPhone does.
