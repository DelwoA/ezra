# The first load of a speech model after an update of the app, 24 December 2026

## Setup

- Commit 02fe8ba with the open pull requests 11, 12 and 14, and a local change that writes down how long each load took. Debug build
- iPhone 12 Pro Max (`iPhone13,4`), iOS 27.3.1, on the cable. Full Access on, Low Power Mode off
- Model: `small.en`, installed and used before on this version of iOS
- The iPhone was hot: iOS reported its highest thermal state in all six loads

## Steps

1. Installed the app over itself with `devicectl`. The model and the settings stayed.
2. Started it six times. Each time the app was closed after the model had loaded. Every second start left out WhisperKit's extra pass (`prewarm`).
3. In an earlier run, after another install, dictated 9.5 seconds with a recording instead of the microphone, about 14 seconds after the start of the app.

## Result

| Start | Extra pass | Load, seconds | Footprint after it |
|---|---|---|---|
| 1, after the install | yes | 60.55, of which 51.61 the encoder | 97 MB |
| 2 | no | 1.32 | 81 MB |
| 3 | yes | 1.32 | 48 MB |
| 4 | no | 1.20 | 81 MB |
| 5 | yes | 1.40 | 48 MB |
| 6 | no | 1.28 | 81 MB |

The dictation of step 3 gave its text 39.9 seconds after the tick, while the home page had said "Ready.". Later dictations in the same start took 0.9 to 4.9 seconds.

Core ML prepares the model again after an install. The app did not know that, which the change next to this page repairs. Its message has not been seen on an iPhone yet.

## Surprises

- Section 5.2 of the architecture document left open whether an update makes Core ML prepare the model again. It does, at least for an app that is installed over itself like this. An update from TestFlight has not been measured.
- `prewarm` costs about a tenth of a second once the model is prepared, and the app needs less memory after it.

## Would the App Group keep the prepared model?

The folder of the app changes with each install, and the shared folder of the App Group does not. So the same iPhone loaded the model from there too, on the same day and just as hot.

| Start | Place of the model | Load, seconds |
|---|---|---|
| After an install | The app's own folder | 137.48 |
| Model moved, then started | App Group | 80.38 |
| Next start | App Group | 1.59 |
| After an install | App Group | 110.29 |

It does not help. The model stays in the app's own folder.

## What the old copies cost

After a day of installs over each other, the app held 1.6 GB on this iPhone. 0.5 GB of that was the downloaded model, and 1.1 GB were copies that Core ML had prepared, in the app's `Library/Caches`: one of 387 MB and four of 177 MB. All were older than the installation. iOS had deleted others by itself, but the phone still ran out of storage. The app now deletes them at its first launch after an update.

Seen on the same iPhone on the same day, with a Debug build that has #20: before the update there were five folders with 81 MB, and the names of all five were gone after the first launch of the next build. Five new ones with 81 MB had taken their place, and the downloaded model was still there.
