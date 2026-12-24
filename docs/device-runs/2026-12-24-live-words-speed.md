# How far live words are behind the voice, 24 December 2026

## Setup

- This branch with the open pull requests 11 and 14, and local changes that play a recording. Debug build
- iPhone 12 Pro Max (`iPhone13,4`), iOS 27.3.1, on the cable. Full Access on, Low Power Mode off
- Model: `small.en`. The entitlements are those of the repository, so none for work on the Neural Engine in the background
- The iPhone was hot before the first dictation: "serious" in the first run and "critical", the highest state, in the second. It had prepared speech models several times just before. How warm live words make a cool iPhone is not measured

## Steps

1. Run A: a recording of made-up sentences took the place of the microphone. Five dictations from the keyboard inside the app.
2. Run B: the real microphone was on, which keeps the app running in the background, and the recording took the place of its sound. Two dictations inside the app, then four from the keyboard in the search field of the Settings app.
3. Read the numbers from the Live words test page.

## Result

Times in seconds. The delay is how far the words are behind the voice, for drafts of up to 14 seconds of audio.

| Run | Where | Recorded | Drafts, failed | Delay, median | Delay, longest | Text after the tick |
|---|---|---|---|---|---|---|
| A | In the app | 7.0 | 5, 0 | 1.7 | 1.7 | 0.9 |
| A | In the app | 9.8 | 8, 0 | 1.7 | 2.1 | 1.2 |
| A | In the app | 13.7 | 10, 0 | 1.8 | 3.0 | 1.6 |
| A | In the app | 21.4 | 13, 0 | 1.8 | 3.3 | 4.9 |
| B | In the app | 7.3 | 5, 0 | 1.6 | 1.9 | 0.9 |
| B | Behind Settings | 7.3 | 5, 0 | 1.8 | 1.9 | 1.0 |
| B | Behind Settings | 10.0 | 7, 0 | 1.8 | 2.2 | 1.5 |
| B | Behind Settings | 14.1 | 9, 0 | 1.9 | 4.0 | 3.1 |
| B | Behind Settings | 22.1 | 11, 0 | 1.9 | 3.7 | 4.6 |

- Drafts of more than 14 seconds of audio took 1.8 seconds in run A and 2.7 in run B, and their words were 3.9 and 4.7 seconds behind.
- Stopping a draft at the tick took 0.02 seconds.
- Without drafts, a dictation of 6.7 seconds gave its text 1.0 second after the tick.
- Memory of the app: 100 to 105 MB with drafts, 85 MB without, at most 120 MB.

## Surprises

- iOS ran the model behind another app as fast as in the app, and refused nothing, without the entitlement that its documentation asks for. That is one iPhone and one version of iOS. The app was recording at the time.
- The plan allows a median of 2.5 seconds and a longest delay of 5. Both runs stay below, so the words can be shown. Drafts of more than 14 seconds are slower than the 1.5 seconds it allows, so long dictations need shorter pieces.
