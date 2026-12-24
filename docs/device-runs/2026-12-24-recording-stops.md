# The app is closed in the middle of a dictation, 24 December 2026

## Setup

- A test build of this branch, with notes about times and with a recording of made-up sentences in place of what the microphone hears. The microphone itself was on. Debug build, driven by UI tests over the cable
- iPhone 12 Pro Max (`iPhone13,4`), iOS 27.3.1, on the cable, Full Access on, model `small.en` already prepared
- The iPhone was cool ("nominal") when each dictation began. Hot from preparing the model, it had rested for 6 minutes before that

## Steps

1. Tapped the microphone in the keyboard, in the search field of Settings. Ezra opened, and the test went back to Settings.
2. After 15 seconds of speech, ended the app from outside, as iOS does.
3. Tapped "Get the text". Ezra opened. Went back to Settings 2 seconds later.
4. Tapped "Insert".

## Result

| What | Result |
|---|---|
| Live words behind Settings, until the app ended | Pass |
| "Recording stopped", "Your recording is saved (0:15)" and the last words | Pass, 1.9 seconds after the app was ended, in both runs |
| "Get the text" opens Ezra, which shows that it writes | Pass |
| The model, loaded again | 2.1 seconds |
| The text, written while Settings was in front | 2.0 seconds more |
| "Your text is ready" in the keyboard, without a tap | Pass. The text did not go in by itself, because iOS gives the field another identifier after the way through the app |
| The text in the field after "Insert" | Complete, all 286 characters, once |

The app writes a new loudness for each piece of sound. In these dictations, no two were more than 0.2 seconds apart, so the limit of 1.5 seconds is far away.

## Every way out of the sheet

On the same iPhone, with a made-up sentence in place of the speech model and an app that falls silent in the middle. This shows the sheet and its buttons, not how the model writes.

| What | Result |
|---|---|
| In a dark app, upright: the sheet, "Throw away", "Keep" in the place where the finger still is, then "Get the text" | Pass, the text went in once (25 December) |
| In a light app and on its side: the sheet and its buttons | Pass |

## Surprises

- An iPhone that nobody touches locks itself, also while the keyboard waits for a text. In a first run that ended the test before anybody had tapped "Insert".
- A warm iPhone ("serious") has no live words, so the sheet shows no last words then.

Not tried: a call, Siri or a headset that takes the microphone away; how the alarm feels; the sheet on an iPhone that is really full.
