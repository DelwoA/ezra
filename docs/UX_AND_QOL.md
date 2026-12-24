# UX and quality of life

This document defines how Ezra behaves for the person using it. The [architecture document](../ARCHITECTURE_AND_PLAN.md) defines how the parts work.

## Scope

| Feature | v1 | v1.1 or later |
|---|---|---|
| Microphone | Tap to start and stop; hold to talk during a warm session | Adjustable hold delay |
| Editing | Space bar as a trackpad, swipe on delete for a word, two spaces for a full stop | Moving by line |
| Undo | Last insertion | History |
| Glossary | Exact replacement after transcription | Hints to the Whisper model |
| Spoken commands | "New line", "new paragraph" | Brackets, dashes and other symbols |
| QWERTY | Three layers, shift, repeat delete, globe | Autocorrect, suggestions, swipe typing |
| Session | 1 minute since last use, 60-minute cap, Live Activity | Action Button shortcut |

## The app and the keyboard

The keyboard is the product. The app sets it up and holds the models, and has no recorder of its own. It has three pages:

| Page | What is there |
|---|---|
| Setup (opens first) | A list of what is still missing: model, microphone, keyboard with Full Access, and the steps in Settings. Once all is there, one card that also starts and ends a session. Below it, the Quick Test Pad to try the keyboard |
| Models | Storage used, and a card for each model: size, language, relative speed and accuracy, memory it needs, and which one is recommended for this iPhone. Download, Pause, Cancel, Resume, Repair, Use and Delete |
| Customize | Colours, filler words, the glossary, haptics and their strength, how long the microphone stays ready, its permission, a privacy summary, spoken commands, a switch for the keyboard test, the version |

Each page ends 16 points above the floating tab bar, so the bar never covers a button or text. In landscape, while the keyboard is up, the Setup page shows only the test pad with two lines, because the title and the keyboard leave less than 100 points between them.

## Keyboard views

The extension is UIKit only. It shows the keys, or the listening sheet in front of them.

### Keys (default)

```
+------------------------------------------------+
| [...]           Undo or a message        (mic) |
|  q   w   e   r   t   y   u   i   o   p         |
|    a   s   d   f   g   h   j   k   l           |
| [shift]  z   x   c   v   b   n   m   [delete]  |
| [globe] [123]          [Ezra]         [return] |
+------------------------------------------------+
```

- Letters, numbers (`123`) and symbols (`#+=`), with shift, caps lock (double tap), space, return and repeat delete.
- A pressed letter shows larger above the finger.
- Holding delete removes characters, and after about two seconds whole words. A quick swipe to the left that starts on delete removes one word.
- Holding the space bar for 0.3 seconds turns it into a trackpad: slide to move the cursor, one character for every 9 points. The letters fade meanwhile, and no space is typed.
- Two quick spaces after a word type a full stop and a space.
- Return is orange where it sends, searches, goes somewhere or is done.
- Not in v1: automatic capitals while typing, and accents on a long press.
- The bar above the keys has a small button on the left and the orange microphone on the right. Between them there is nothing most of the time, so nothing distracts. Undo, Insert last or one short message appears there when there is a reason.
- A green dot and a ring on the microphone mean that a session is running, so a dictation starts at once and without opening the app.
- The button on the left shows two shortcuts into the app: its settings and the glossary. X closes them, and so does the next key. The shortcuts are there only while the keyboard may open the app, so not without Full Access and not with the handoff turned off.
- With "Show the keyboard test" on in Customize, the same button also offers Test. The two shortcuts then show only their symbols, so that every button stays at least 44 points wide on a screen of 320 points. See [Keyboard test](#keyboard-test).
- The space bar shows the keyboard's name. VoiceOver says "space".
- The keys must work without Full Access and without a model. App Review guideline 4.4.1 requires this.
- The globe key appears when `needsInputModeSwitchKey` is true.
- Keys never gain a hidden second job, such as holding Return to dictate. Guideline 4.4.1 forbids it.

### Listening sheet

```
+------------------------------------------------+
| (X)                                        (✓) |
|                                                |
|               orange waveform                  |
|               0:07 · Listening…                |
|                                                |
| [globe]      ‹ Swipe left to cancel            |
+------------------------------------------------+
```

- It covers the whole keyboard exactly as long as a dictation runs, also when the user comes back from the app in the middle of a recording.
- X discards the recording. The check mark stops it and inserts the text.
- The time turns amber for the last 10 seconds of the 5 minutes.
- The hint at the bottom appears only while a finger holds the microphone.

### Keyboard test

A diagnostic for TestFlight, not a feature. It is off until the user turns it on in Customize, under "For testing". It answers two questions on a real iPhone: can the keyboard record by itself, and how much memory does it have?

- A tap on Test covers the keys with a panel and listens for about 1.5 seconds. The panel then shows each step in plain words: the permission, the audio session, the start of the recording, how many buffers arrived and the loudest sample. It also shows the memory before and during the recording, whether the app had its microphone on, the iPhone model and the iOS version.
- "Insert result" types that text at the cursor. X closes the panel, and also stops a test that is still running. So does leaving the keyboard.
- Each buffer is measured and dropped. Nothing is written, logged or sent, and the result is gone when the panel closes.
- The result is in English on every phone, because it goes back to the people who build the app.

### Messages

If a dictation cannot start or has failed, the bar above the keys says so in a few words. The message leaves after 4 seconds, with a tap, or with the next key, and it never covers the keys. VoiceOver also hears what to do next. If the app can solve the problem, the message has an arrow, and a tap opens the right page. `KeyboardNotice` in `EzraIPC` decides which message is shown and for how long.

## States

| State | What the user sees | Microphone |
|---|---|---|
| No Full Access | Keys | Grey. A tap says "Enable Full Access in Settings" |
| Unsigned build | Keys | Grey. A tap says "Dictation unavailable in this build" |
| Setup unfinished | Keys | Starts the handoff, if enabled. The app then says what is missing |
| Session off | Keys | Starts the handoff |
| Ready | Keys; green dot during a session | Starts recording; during a session it can also be held |
| Preparing | Sheet, faint dots, "Connecting mic…" | X cancels; the check mark waits |
| Recording | Sheet, live waveform, elapsed time, "Listening…" | X cancels; the check mark stops and inserts |
| Transcribing | Sheet, faint dots, "Transcribing…", progress in the check mark | X cancels |
| Inserted | Keys, "Undo" | Starts recording |
| Stopped at 5 minutes | The text is inserted, and a message says why it ended | Starts recording |
| Result waiting | Keys, "Insert last", or "Insert again?" if it may already be in the text | Starts recording |
| App stopped answering | "Session ended, tap the mic" | Starts again |
| Failed | The reason in a few words | Tries again |

The waveform moves only when real audio arrives, so a dead microphone never looks alive.

Every failure names its cause: microphone permission missing, model missing, interrupted by a call, no speech heard, not enough memory, or Ezra was closed.

## Recording

- **Tap:** starts and stops. Works on every route.
- **Hold:** holding the microphone for 0.35 seconds starts recording, and lifting the finger stops it and inserts the text. Sliding more than 60 points to the left first throws the recording away instead. It works only during a session, because the handoff would leave the app under the finger. Without a session, a long press is a tap. If iOS takes the touch away, the recording goes on without the finger.
- **First word:** during a session the app keeps the last 0.4 seconds of audio in memory, so the first word is not cut off. This audio is never written to disk unless a dictation starts.
- **Length:** one dictation can last 5 minutes. Ezra then stops and transcribes what it has.
- **Fits in:** the keyboard adds the spaces a dictation needs around it, and a capital at the start of a sentence, unless the field switches capitals off. Names and code such as "iPhone" or "parseDate()" keep their form.
- **Text arrives once:** the app transcribes while you speak to shorten the wait, but the keyboard inserts only the final text.
- Ezra never presses Return or Send. In a field where Return sends, searches or goes on, a dictated line break becomes a space.

## Opening Ezra when no session is active

1. The user taps the mic. The keyboard opens the Ezra app, which starts recording at once.
2. The app shows one full page: "Mic armed", how long it stays ready, and how to go back. It says so only once audio arrives. X throws the recording away, and Stop also turns the microphone off. The page has a window of its own, so an open glossary editor cannot cover it and keeps what was typed. If the model or the permission is missing, the page says so and has the button that solves it. If the user was in Ezra already, for example at the test pad, there is no way back to show, so the page stays away.
3. The user swipes back, speaks, and taps the check mark on the keyboard's listening sheet. The app's page is gone the next time the app is opened, unless the dictation is still running.
4. The text is inserted if iOS says that the same field is still active. Otherwise the "Insert last" button appears. In the Simulator that is the case after every handoff.

Since iOS 26.4 an app cannot return the user automatically, so no text in Ezra may promise that.

`EzraFeatureFlags.coldHandoffEnabled` controls this route. When it is off, the mic says "Open Ezra to arm the mic" and launches nothing, and the arrows and the button for the shortcuts are gone. The same message appears if iOS refuses to open the app. The keyboard must be complete enough to ship that way.

## Formatting

There is one way to dictate: tap the microphone, speak, and the text is inserted. The app formats every dictation in this order:

1. Trim the whitespace around the text.
2. Remove "um", "uh" and "erm". This is on by default, and a switch in Customize turns it off.
3. Carry out spoken commands.
4. Apply the glossary.

The keyboard then adds the spaces that fit the cursor. Because of the order, "um, new line" still works while fillers are removed. Words such as "like" and "you know" stay, because they are often meant. Filler removal and spoken commands apply to English only in v1.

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

After an insertion, a button above the keys offers one-tap undo.

- It removes exactly the inserted characters, and only when the text before the cursor still ends with them. iOS may show the keyboard only part of a long text, so Ezra compares the part it can see.
- The text after the cursor and the field must be the same too, and nothing may be selected.
- It disappears on any key press, edit, cursor move or new dictation, or when the keyboard closes.
- If the text cannot be checked, Undo is not offered. Undo must never delete something the user wrote.

The keyboard's own insertion also triggers the text-changed callbacks, sometimes before the new text is visible. The code ignores that first change, and checks the text again 0.2 seconds later.

## Haptics

| Event | Feedback |
|---|---|
| Key press | Light impact, at 40%, 65% or 100% for Subtle, Standard and Crisp |
| Trackpad starts, word deleted, or lifting the finger now cancels | Light impact |
| Cursor moves by one character | Selection |
| Recording starts | Medium impact, before capture opens |
| Recording stops | Rigid impact |
| Text inserted | Success |
| Undo | Soft impact |
| Cancelled | Light impact |
| Failed | Error |

- Call `prepare()` when the keyboard appears and after each event.
- The app calls `setAllowHapticsAndSystemSoundsDuringRecording(true)`, because iOS mutes haptics during recording by default. Apple documents this for the recording app. M0.5 tests whether it also covers the keyboard, which is a separate process.
- Sources disagree on whether keyboard haptics need Full Access. M0.5 tests both.
- A setting turns haptics off, and another sets the strength of the keys. No state may depend on haptics alone.

## Session and Live Activity

- The user can choose Off, 1 (default), 3, 5 or 15 minutes, or 1 hour. The time counts from the last use, and each dictation restarts it. With Off, the microphone stops after each dictation.
- A session always ends 60 minutes after it started. If a dictation is running at that moment, it finishes first.
- A session starts with a dictation, or with Start session on the app's Setup page. That page counts down to the end of the session and has an End button.
- The Live Activity shows the remaining time and a Stop button. Stop turns off the microphone at once. If a recording is running, what was said so far is still transcribed and inserted.
- During a dictation the Live Activity counts up and says "Listening". It never shows what was said.
- If the user has disabled Live Activities, the session still works, and the app and keyboard show its state. Customize says that the Lock Screen does not show the session.
- If the user swipes the Live Activity away, the session goes on and the activity stays away until the next session.
- A phone call, Siri or a change of the microphone, such as a headset being connected, ends the session. iOS may not let the app restart the microphone from the background, so Ezra says the session ended.
- Music in other apps goes on during a session.

## Language model test

A diagnostic for TestFlight, not a feature. It is in Customize, under "For testing", and answers one question on a real iPhone: can a language model run beside the speech model, with enough memory and speed to be useful? Dictation does not use it.

- The page shows the model with its size, and asks before each download. Pause, Resume, Repair and Delete work as on the Models page.
- "Test here" lets the model clean up six built-in sentences, first on the processor and then on Metal. Two of the words are names from a small glossary. The page shows which sentence is running.
- The test runs beside the loaded speech model, because that is how it would be used. If none is loaded, the page says that the result will show too little memory. While a speech model loads or a dictation runs, the test cannot start.
- Stop, leaving the app, a dictation and a speech model that has to load all end the test. What was measured stays. The engine finishes reading its prompt first, which can take a few seconds. A speech model waits for that before it loads, and Ezra asks iOS for the time if the user has left. The iPhone does not lock itself during the test.
- If too little memory is free, the test does not load anything, and the message says how much it needs and how much is left.
- If the app closed during the last test, the page says so and does not try again by itself.
- The last result stays on the page, and "Copy result" copies it as text. It is in English on every phone, like the keyboard test. It holds the time of the start, the iPhone model, versions, memory, heat, times and the six answers.

## Onboarding

The Setup page covers these steps in a list that ticks itself off. A flow of its own for the first launch is not built.

1. **Promise:** "Your voice stays on this iPhone. Ezra uses the internet only to download models."
2. **Microphone:** ask for permission, and explain the orange indicator before the user first sees it.
3. **Model:** preselect one for this iPhone, show its size, download and check it. Then prepare it with a progress screen. Preparation can take a minute and must stay in the foreground.
4. **Keyboard:** show the steps in Settings to add Ezra.
5. **Full Access:** explain that the keyboard needs it to exchange commands and text with the app, and that the keyboard makes no network requests. Say that QWERTY works without it.
6. **Try it:** a text field in the app for a first dictation.

The app cannot read the Full Access setting. The keyboard writes a small marker once it has access, and onboarding waits for it. If access is turned off later, the marker is out of date, so the app shows when it last heard from the keyboard.

After step 3, everything works in airplane mode.

## Colours

`Design/Palette.swift` holds every colour once, and the app, the keyboard and the Live Activity compile it. The dark set was designed first: near-black pages, charcoal cards, and one warm orange accent. The app and the keyboard are dark unless the user chooses Light, or System to follow the phone. The Live Activity is always dark.

- The accent marks the one main action, the running microphone and what is chosen. Green means ready, amber needs attention, and red is only for errors, deleting and the Stop button of the Live Activity.
- The strip that iOS draws above a keyboard follows the phone and not the keyboard. The light set is made to match it.
- Text on the accent is dark in the dark set and white in the light set, so that it stays readable.

## Accessibility

- Every control has a VoiceOver label, and a hint where the label does not say what will happen. State changes are announced.
- Punctuation keys are spoken by name. Caps lock is also an action on Shift, because two quick taps are not possible with VoiceOver.
- VoiceOver users start and stop with a double tap. Hold is never the only way.
- Text follows the chosen text size. In the keyboard it stops growing where it would no longer fit (letters at 30 points, function keys at 22), and keys never move or shrink. The full message goes to VoiceOver.
- In the app, rows become columns and screens scroll at the largest sizes.
- Reduce Motion replaces the waveform with a level bar, and stops the ring, the arc and the arrows on the handoff page. The listening sheet then only fades and does not grow.
- Recording is shown by shape and text as well as colour.

## Keyboard memory rules

The budget is under 30 MB in steady use and under 45 MB at peak. iOS does not publish its limit; reports range from about 30 to 90 MB. These numbers are targets until M0.5 and M2 measure them.

1. UIKit only. No SwiftUI, WebKit or Core ML in the extension. AVFAudio is there for the [keyboard test](#keyboard-test) alone, in one file. The keyboard links it even while the test is off, and what that costs has not been measured on an iPhone.
2. Only the view in front exists. The key grid is released once the listening sheet covers it, and drawn again when the sheet leaves.
3. QWERTY is one view that draws its keys and finds touches itself, not a view per key.
4. No blur, no offscreen rendering and no stacked full-size images. One full-keyboard image costs about 4 MB at 3x scale. Backgrounds are plain colours, which need none.
5. The waveform is one shape layer fed from a small fixed buffer. It is redrawn for each frame only while the bars move to a new level.
6. Audio, models, glossary, formatting and history stay in the app.
7. No images where an SF Symbol works, and no custom fonts.
8. The process is reused, so leaks add up. The memory test shows and hides the keyboard 50 times.

| Feature | Cost in the keyboard |
|---|---|
| Top bar | Three buttons, plus the last inserted text. The two shortcuts exist only while they are shown |
| Listening sheet | A few labels and buttons, in place of the keys |
| Waveform | One layer and 24 numbers |
| QWERTY | One view, drawn once per key press or layer change, and one small view for the letter above the finger. It goes when iOS warns about memory |
| Haptics | Six system generators |
| Keyboard test | AVFAudio is linked. The rest exists only while the panel is open, in place of the keys |
| Glossary, commands, filler words | None; they run in the app |
| Session countdown | None; the app and Live Activity own it |
