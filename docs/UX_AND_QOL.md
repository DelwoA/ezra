# UX and quality of life

This document defines how Ezra behaves for the person using it. The [architecture document](../ARCHITECTURE_AND_PLAN.md) defines how the parts work.

## Scope

| Feature | v1 | v1.1 or later |
|---|---|---|
| Modes | Prompt and Dictation | More presets |
| Microphone | Tap to start and stop; hold to talk during a warm session | Adjustable hold delay |
| Undo | Last insertion | History |
| Glossary | Exact replacement after transcription | Hints to the Whisper model |
| Spoken commands | "New line", "new paragraph" | Brackets, dashes and other symbols |
| QWERTY | Three layers, shift, repeat delete, globe, mic key | Autocorrect, suggestions, swipe typing |
| Session | 15 minutes since last use, 60-minute cap, Live Activity | Action Button shortcut |

## Keyboard views

The extension is UIKit only. It has two views and shows one at a time.

### Dictation Pad (default)

```
+------------------------------------------------+
| [Prompt | Dictation]   status / waveform  [ABC] |
|                                                |
|                    ( mic )                     |
|              [ Undo last insertion ]           |
|                                                |
| [globe]  [,] [.] [?]   [space]  [delete] [return] |
+------------------------------------------------+
```

### QWERTY

- Letters, numbers (`123`) and symbols (`#+=`), with shift, caps lock (double tap), space, return and repeat delete.
- Holding delete removes characters, and after about two seconds whole words.
- Not in v1: automatic capitals, key previews and accents on a long press.
- The top bar stays in place: mode pill, status and a mic key. The mic key returns to the pad and starts dictation.
- QWERTY must work without Full Access and without a model. App Review guideline 4.4.1 requires this.
- The globe key appears when `needsInputModeSwitchKey` is true.
- Keys never gain a hidden second job, such as holding Return to dictate. Guideline 4.4.1 forbids it.

## States

| State | What the user sees | Mic button |
|---|---|---|
| No Full Access | "Turn on Full Access to dictate" and the steps. QWERTY works. | Explains, does not record |
| Unsigned build | "Dictation unavailable". QWERTY works. | Explains, does not record |
| Setup unfinished | "Finish setup in Ezra" | Opens the handoff, if enabled |
| Session off | "Tap to open Ezra" | Starts the handoff |
| Ready | "Ready", with a small session dot | Starts recording |
| Preparing | Dim, still waveform | Cancels |
| Recording | Live waveform and elapsed time | Stops |
| Transcribing | Progress indicator | Disabled; a Cancel button is shown |
| Inserted | Undo pill | Starts recording |
| Result waiting | "Insert last dictation" chip | Starts recording |
| App stopped answering | "Ezra stopped": open it to finish the text, or start again | Starts recording |
| Failed | One line with the reason and the next step | Starts recording |

The waveform moves only when real audio arrives, so a dead microphone never looks alive.

Every failure names its cause: microphone permission missing, model missing, interrupted by a call, no speech heard, not enough memory, or Ezra was closed.

## Recording

- **Tap:** starts and stops. Works on every route.
- **Hold (planned):** holding for 0.35 seconds starts push-to-talk, and lifting the finger stops it. It works only during a warm session, because the handoff leaves the app under the finger.
- **First word:** during a session the app keeps the last 0.4 seconds of audio in memory, so the first word is not cut off. This audio is never written to disk unless a dictation starts.
- **Length:** one dictation can last 5 minutes. Ezra then stops and transcribes what it has.
- **Text arrives once:** the app transcribes while you speak to shorten the wait, but the keyboard inserts only the final text.
- Ezra never presses Return or Send. In a field where Return sends, searches or goes on, a dictated line break becomes a space.

## Opening Ezra when no session is active

1. The user taps the mic. The keyboard opens the Ezra app, which starts recording at once.
2. The app shows a large recording state and an animation: swipe right along the bottom edge to go back.
3. The user swipes back, finishes speaking and taps stop in the keyboard. Stopping in the app also works.
4. The text is inserted if iOS says that the same field is still active. Otherwise the "Insert last dictation" chip appears. In the Simulator that is the case after every handoff.

Since iOS 26.4 an app cannot return the user automatically, so no text in Ezra may promise that.

`EzraFeatureFlags.coldHandoffEnabled` controls this route. When it is off, the mic shows "Open Ezra" with "Open Ezra to start a session, then come back here", and launches nothing. The same text appears if iOS refuses to open the app. That screen must be complete enough to ship.

## Modes

The pill in the top bar switches modes and remembers the last choice. Both modes use one formatter with different options.

| Step | Prompt | Dictation |
|---|---|---|
| Trim outer whitespace | Yes | Yes |
| Remove "um", "uh", "erm" | Yes | No |
| Spoken commands | Yes | Yes |
| Glossary | Yes | Yes |
| Spacing around the cursor | Yes | Yes |

The steps run in this order, so "um, new line" still works in Prompt mode. Words such as "like" and "you know" stay, because they are often meant. Filler removal and spoken commands apply to English only in v1.

## Spoken commands

| Say | Get |
|---|---|
| "new line" | One line break |
| "new paragraph" | Two line breaks |

Whisper often adds punctuation around a command, such as "New line." The formatter removes it, along with a comma or semicolon in front of the command. A full stop or question mark in front stays. A command counts only when it stands alone between pauses or punctuation, so "add a new line of code" stays as spoken. The test suite holds sentences that must not change.

Whisper already writes most punctuation. Spoken symbols are left out of v1 because words like "dash" and "period" are common in prose.

## Personal glossary

The user edits the glossary in the app: what Whisper writes, and what it should be. For example, "whisper kit" becomes "WhisperKit".

- Matches whole words and ignores case. A space in an entry also matches a hyphen.
- The longest match wins.
- Replaced text is not searched again, so entries cannot trigger each other.
- Empty and duplicate entries are rejected when saved.
- The same input always gives the same output.

The list is one file in the App Group, written and read only by the app. Replacement runs in the app after transcription, so the keyboard gets text that is already corrected and never loads the glossary. Passing the terms to Whisper as a prompt is left for later: WhisperKit has had bugs where a prompt gave an empty result, and [one is still open](https://github.com/argmaxinc/argmax-oss-swift/issues/525).

## Undo last insertion

After an insertion, a pill offers one-tap undo.

- It removes exactly the inserted characters, and only when the text before the cursor still ends with them. iOS may show the keyboard only part of a long text, so Ezra compares the part it can see.
- The text after the cursor and the field must be the same too, and nothing may be selected.
- It disappears on any key press, edit, cursor move or new dictation, or when the keyboard closes.
- If the text cannot be checked, the pill is not offered. Undo must never delete something the user wrote.

The keyboard's own insertion also triggers the text-changed callbacks, sometimes before the new text is visible. The code ignores that first change, and checks the text again 0.2 seconds later.

## Haptics

| Event | Feedback |
|---|---|
| Key press | Light impact |
| Mode change | Selection |
| Recording starts | Medium impact, before capture opens |
| Recording stops | Rigid impact |
| Text inserted | Success |
| Cancelled | Light impact |
| Failed | Error |

- Call `prepare()` when the keyboard appears and after each event.
- The app calls `setAllowHapticsAndSystemSoundsDuringRecording(true)`, because iOS mutes haptics during recording by default. Apple documents this for the recording app. M0.5 tests whether it also covers the keyboard, which is a separate process.
- Sources disagree on whether keyboard haptics need Full Access. M0.5 tests both.
- A setting turns haptics off. No state may depend on haptics alone.

## Session and Live Activity

- The user can choose Off, 5 minutes, 15 minutes (default) or 1 hour. The time counts from the last use, and each dictation restarts it. With Off, the microphone stops after each dictation.
- A session always ends 60 minutes after it started. If a dictation is running at that moment, it finishes first.
- A session starts with a dictation, or with "Keep the microphone ready" in the app. The app shows until when the microphone stays on, and an "End session" button.
- The Live Activity shows the remaining time and a Stop button. Stop turns off the microphone at once. If a recording is running, what was said so far is still transcribed and inserted.
- During a dictation the Live Activity counts up and says "Dictating". It never shows what was said.
- If the user has disabled Live Activities, the session still works, and the app and keyboard show its state. Settings says that the Lock Screen does not show the session.
- If the user swipes the Live Activity away, the session goes on and the activity stays away until the next session.
- A phone call, Siri or a change of the microphone, such as a headset being connected, ends the session. iOS may not let the app restart the microphone from the background, so Ezra says the session ended.
- Music in other apps goes on during a session.

## Onboarding

1. **Promise:** "Your voice stays on this iPhone. Ezra uses the internet only to download the speech model."
2. **Microphone:** ask for permission, and explain the orange indicator before the user first sees it.
3. **Model:** preselect one for this iPhone, show its size, download and check it. Then prepare it with a progress screen. Preparation can take a minute and must stay in the foreground.
4. **Keyboard:** show the steps in Settings to add Ezra.
5. **Full Access:** explain that the keyboard needs it to exchange commands and text with the app, and that the keyboard makes no network requests. Say that QWERTY works without it.
6. **Try it:** a text field in the app for a first dictation.

The app cannot read the Full Access setting. The keyboard writes a small marker once it has access, and onboarding waits for it. If access is turned off later, the marker is out of date, so the app shows when it last heard from the keyboard.

After step 3, everything works in airplane mode.

## Accessibility

- Every control has a VoiceOver label, and a hint where the label does not say what will happen. State changes are announced.
- Punctuation keys are spoken by name. Caps lock is also an action on Shift, because two quick taps are not possible with VoiceOver.
- VoiceOver users start and stop with a double tap. Hold is never the only way.
- Text follows the chosen text size. In the keyboard it stops growing where it would no longer fit (letters at 30 points, function keys at 22), and keys never move or shrink. The full message goes to VoiceOver.
- In the app, rows become columns and screens scroll at the largest sizes.
- Reduce Motion replaces the waveform with a level bar, and stops the swipe hint and symbol animations.
- Recording is shown by shape and text as well as colour.

## Keyboard memory rules

The budget is under 30 MB in steady use and under 45 MB at peak. iOS does not publish its limit; reports range from about 30 to 90 MB. These numbers are targets until M0.5 and M2 measure them.

1. UIKit only. No SwiftUI, WebKit, Core ML or AVFAudio in the extension.
2. Only the visible layout exists. Switching views releases the other one.
3. QWERTY is one view that draws its keys and finds touches itself, not a view per key.
4. No blur, no offscreen rendering and no stacked full-size layers. One full-keyboard layer costs about 4 MB at 3x scale.
5. The waveform is one shape layer fed from a small fixed buffer.
6. Audio, models, glossary, formatting and history stay in the app.
7. No images where an SF Symbol works, and no custom fonts.
8. The process is reused, so leaks add up. The memory test shows and hides the keyboard 50 times.

| Feature | Cost in the keyboard |
|---|---|
| Mode pill, chips and undo | A few labels, plus the last inserted text |
| Waveform | One layer and 24 numbers |
| QWERTY | One view, drawn once per layer change |
| Haptics | Five system generators |
| Glossary, commands, modes | None; they run in the app |
| Session countdown | None; the app and Live Activity own it |
