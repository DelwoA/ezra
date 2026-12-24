# Split keys on an iPhone, 24 December 2026

## Setup

- Debug build of this branch, joined with the branches that build on it. Driven by UI tests over the cable, with made-up words and `--demo`, so no model and no microphone
- iPhone 12 Pro Max (`iPhone13,4`), iOS 27.3.1, dark mode. The light pictures come from the app's own launch argument for its appearance

## Steps

1. `SplitKeysUITests` without the switch in Customize: typed on both sides of the gap, held a key beside the gap, and used each of the two space bars.
2. `PhoneStackTests`, a test that is in no pull request: in the app's test field, upright and with the phone on its side, in dark and in light. It takes a picture of the letters, the numbers, the clipboard and the listening panel.
3. After the fix for the panel (see below), step 2 again.

## Result

- All three tests passed: letters on both sides and in the gap itself, the row of a held key inside the screen, and one space for each tap on either bar.
- The rows step in as in the picture that the owner picked, in dark and in light, and the bar keeps its place with the microphone at the right end.
- The keyboard is 692 points wide on this iPhone's 926. The strips beside it belong to iOS and take the colour of its keyboard.
- When the phone turns back, the upright keys are there again.

## Surprises

- When the listening panel was open with the phone on its side, the even grey surface of the split keys stayed behind it as a cloud with a hard end. The Simulator's pictures had the same, but nobody saw it there. Now the surface changes together with the panel, and the pictures after the fix show none, in dark and in light.
- The live words were missing on the panel on its side. The iPhone had reached the thermal state "serious" by then, and Ezra makes no drafts from that state on. The upright pictures of the same run show them.

Not shown: two thumbs at once, VoiceOver, the switch in Customize on an iPhone, and any other iPhone.
