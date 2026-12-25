# App Review notes

The text to send with a submission, and what must be true before it is sent. Everything here describes the code as it is. If a change makes a sentence wrong, change this file in the same pull request.

## Notes for the reviewer

Copy this section into "Notes" in App Store Connect.

> **What the app does.** Ezra is a dictation keyboard. The user speaks, and the text is typed into the app they are using. Speech is turned into text by a Whisper model that runs on the iPhone.
>
> **Why there are two parts.** iOS gives a keyboard extension too little memory for a speech model, and no reliable way to record. The app records and transcribes. The keyboard shows the controls and inserts the text. They exchange small files in a shared App Group container.
>
> **Why the app uses the audio background mode.** The user dictates while another app is on screen, so the microphone has to keep working after they leave Ezra. The background mode records speech for this and does nothing else. The app plays no audio, and does not use the mode to stay alive for other work.
>
> **How the user stays in control.**
> - Only the user starts a session, by tapping the microphone or "Get the text" in the keyboard, or Start session on the app's Setup page (Customize, Setup). It always starts while Ezra is on screen.
> - While the microphone is on, iOS shows its orange indicator, and a Live Activity shows the remaining time with a Stop button. Stop turns the microphone off at once.
> - A session ends by itself 1 minute after the last dictation. The user can choose 3, 5 or 15 minutes, 1 hour, or Off, which turns the microphone off after each dictation. After 60 minutes the session always ends; a dictation that is running at that moment may finish first.
> - A phone call, Siri or a change of the microphone ends the session. What the user had said before is still transcribed and handed to the keyboard, and nothing more is recorded.
> - If the user has turned Live Activities off, the app's Setup page shows the state and an End session button.
>
> **What happens to the audio.** During a session but outside a dictation, the app keeps only the last 0.4 seconds, in memory, so that the first word is not cut off. During a dictation, the app also writes the recording to a file in its own container, because iOS may close the app while the user goes on speaking. The keyboard cannot open the file. It has file protection (complete unless open) and is left out of backups. The app deletes it as soon as the text is ready. If there is no text yet, because the app was closed or something failed (no model, too little memory or storage), the recording is kept for one day at most, so that the user can still get the text, and the app deletes it the next time it runs after that. The recording never leaves the iPhone.
>
> **Get the text.** If the app was closed or stopped in the middle of a dictation, or could not write its text, the keyboard says "Recording stopped" and shows the button "Get the text". A tap lets Ezra write the text from the saved recording, and opens it first if it does not run. This needs no microphone. As with every tap that opens Ezra from the keyboard, it also starts the usual session of one minute, with the orange indicator and the Live Activity, so that the user can go on dictating. The home page of the app shows the same recording, with "Get the text" and "Throw away".
>
> **The keyboard test.** Customize has a switch, "Show the keyboard test", which is off by default. It adds a Test button behind the "…" at the top of the keyboard's clipboard. A tap on Test tries to listen for about two seconds inside the keyboard, to find out whether iOS allows that, and shows the result and the keyboard's memory use on screen. The sound is measured in memory and dropped at once. It is never written, logged or sent, and dictation does not use this path. It has no Live Activity, because it ends by itself after about two seconds. The keyboard has a microphone permission text for this test only.
>
> **The language model test.** Customize also has a page called "Language model test". It is there to find out whether an iPhone has enough memory and speed for a language model, and dictation does not use it. If the user asks for it, the page downloads the open model Qwen3.5 0.8B (532.5 MB), after a question that names the size. A tap on Test here lets the model clean up six sentences that are part of the app, and shows the speed, the memory use and the six answers. It runs only while the app is on screen. When the user leaves, it stops as soon as the step in progress is done, usually within seconds, and then frees the memory. The model file is data for the llama.cpp library inside the app, and contains no code that the app runs. The user can delete it on the same page.
>
> **Live words.** While the user dictates, the keyboard shows the words that the speech model has understood so far. The model runs on the iPhone and works only on the dictation that the user started. The words are only shown: when the user taps the check mark, the final text is inserted and nothing else. They are in the folder that the app shares with its keyboard until the recording ends. The switch "Live words" in Customize turns them off. The microphone does not stay on any longer because of them.
>
> **The live words test.** Customize also has a page called "Live words test". It is there to find out whether an iPhone is fast enough for live words. The page shows times, memory use and heat for the last ten dictations, with live words on or off, and no words. The list is gone when the app closes. Only the numbers of the last dictation stay in the app, until the next one.
>
> **Clipboard history.** Off until the user turns it on in Customize, Clipboard. The page says what is kept before the switch, and that most passwords are kept like any other text, because apps on iPhone rarely mark them. The keyboard then adds the last copied text, link or picture when the user opens the clipboard with the button at the top left, and keeps it on the device for 24 hours. A tap inserts a text. A keyboard cannot insert a picture, so a tap puts it back on the clipboard of the iPhone, and the user pastes it. In the app the user can choose 1 hour or 7 days instead. Holding a card pins it, so that it stays, or deletes it. iOS asks the user before the keyboard may read a copy from another app. Until they have allowed that for good in Settings, the keyboard only sees that something new was copied, without reading it, and offers to add it. After that, new copies join by themselves while the keyboard is on the screen, and the clipboard button is filled for a second each time. Copies marked as secret are left out. Turning the history off erases it, with the pinned copies. Nothing leaves the device, and the app never opens a copy.
>
> **Network.** The app uses the network for one thing: downloading the models that the user chooses, from Hugging Face. The keyboard makes no network requests. There is no account, no analytics and no advertising.
>
> **Full Access.** The keyboard asks for it to exchange files with the app and, if the user turns on Clipboard history, to read what was copied. Without it, the full QWERTY keyboard still works, and the microphone button and the clipboard explain what is missing. The keyboard does not send what is typed. It stores nothing of it, apart from up to 32 emoji that are used often and the chosen skin tones, which it offers again.

## Test steps for the reviewer

> You need an iPhone and an internet connection for step 1 only. No account is needed.
>
> 1. Open Ezra and tap Get started, then Download. The speech model downloads while you go on, and the top of the screen shows how far it is. Tap Continue and allow the microphone.
> 2. Tap Open Settings. On the page of Ezra in Settings, tap Keyboards, then turn on Ezra and Allow Full Access. If Settings opens on its first page, tap Apps and then Ezra. Go back to Ezra. iOS may have closed it, and it then opens on the same page.
> 3. Tap Next, tap the field, and switch to Ezra with the globe key. Once the top of the screen shows a tick for the model, tap the orange microphone, say something, and tap the check mark. The first preparation of the model can take a minute or two, and needs Ezra on the screen. Ezra then shows its home page.
> 4. Open Notes, start a note, and switch to Ezra. It opens as a normal QWERTY keyboard.
> 5. Tap the orange microphone. If no session is active, Ezra opens and starts recording. Swipe right along the bottom edge to go back to Notes, and speak.
> 6. Tap the check mark. The text is inserted. If iOS reports a different text field, tap "Insert" above the keys.
> 7. Tap the microphone again within a minute. This time the recording starts without leaving Notes.
> 8. Finish that dictation, and lock the iPhone right after it. The Live Activity shows the remaining time. Tap Stop. The orange indicator goes away.
> 9. Open Ezra, tap Customize and Clipboard, and turn on Clipboard history. Copy a word in Safari. In Notes, tap the clipboard button at the top left of the keyboard. iOS asks whether Ezra may paste from Safari: tap Allow Paste. The word appears as a card. Tap the card, and the word is in the note. Hold the card: Pin and Delete appear above it. Copy a photo in Photos and open the clipboard again: it is a card too. Tap it, then tap the note and choose Paste.
> 10. In Settings, Apps, Ezra, Paste from Other Apps, choose Allow. Copy another word in Safari, and open the clipboard in Notes. No question comes. Close the clipboard with ABC, select and copy two words in the note, one after the other, and look at the clipboard button: it is filled for a second each time. Both words are in the clipboard.
> 11. Turn on airplane mode and repeat steps 5 to 7. Everything still works.

## Guidelines that matter here

| Guideline | Question a reviewer may ask | Answer in the app |
|---|---|---|
| 2.5.4 Background modes | Is audio in the background used as intended? | Recording that the user started, visible the whole time, with time limits. The guideline names audio playback and not recording, so the notes must explain this. |
| 2.3.1 Accurate notes | Are new features described specifically, and none of them hidden? | The text above, which names live words, the clipboard history and the keyboard test with their switches, the live words test and the language model test; generic notes are rejected |
| 2.5.14 Recording | Is there consent and a clear indication? | Permission text, orange indicator, Live Activity, waveform |
| 2.5.14 Recording | Does the user agree to the clipboard history, and does he see it? | It is off until he turns it on, on a page that says what is kept. A copy is added when he opens the clipboard, and appears there as a card. Once he has allowed pasting for good in Settings, new copies also join by themselves, and the clipboard button is filled for a second when one does |
| 4.4.1 Keyboards | Does it work without Full Access and without a network? | QWERTY does; dictation explains what it needs |
| 4.4.1 Keyboards | Is user activity collected only to improve the keyboard on the device? | Yes. The clipboard history is what the user turned on, stays on the device, and is erased after 24 hours, or the 1 hour or 7 days that he chose. Only what he pins stays longer |
| 4.4.1 Keyboards | Does the keyboard launch other apps? | It opens only its own app: to start the microphone, or to show the page that solves a problem. See below. |
| 2.5.2 Self-contained apps | Does the app download code? | No. Models are data files with a fixed SHA-256, and the code that reads them is in the app. |
| 5.1.1, 5.1.2 Privacy | What is collected? | Nothing |
| 5.1.1, 5.1.2 Privacy | Is the voice stored? Does the user know? | On the iPhone only, until its text is ready, and for one day at most if there is no text yet. The permission text, the introduction and Customize say so. People who update read it once on the home page |
| 5.1.1, 5.1.2 Privacy | Is the clipboard read without asking? Can the user take it back? | Off by default, and iOS asks as well. The reasons and the time are on the page with the switch. Switching off erases everything |

**The risk in 4.4.1.** The guideline says that keyboards must not launch apps other than Settings. The handoff opens Ezra itself, and a reviewer may reject that. `EzraFeatureFlags.coldHandoffEnabled` turns it off without other changes: the ways to the app's pages go too, and the keyboard asks the user to open Ezra and start a session there. If the build is submitted with the flag off, replace steps 5 to 7 with: "Open Ezra, tap Customize, Setup and Start session, go back to Notes and tap the microphone."

## Privacy answers

- App privacy in App Store Connect: "Data Not Collected".
- Microphone permission text: `NSMicrophoneUsageDescription` in `App/EzraApp/Info.plist`, and in `Keyboard/EzraKeyboard/Info.plist` for the keyboard test.
- Privacy policy: [PRIVACY.md](PRIVACY.md).
- Privacy manifests: the app and both extensions each have a `PrivacyInfo.xcprivacy` with no tracking and no collected data. `scripts/check-privacy.sh` compares them with the APIs in the built binaries.

| API category | App | Keyboard | Live Activity |
|---|---|---|---|
| User defaults | `CA92.1`: settings, see below | `CA92.1`: the emoji that are used often, the chosen skin tones, whether the listening sheet opens with room for words, whether the keys are split, whether they are graphite, and whether they type curly quotes | Not used |
| Active keyboards | `3EC4.1`: whether our own keyboard is switched on, for the setup | Not used | Not used |
| File timestamps | `C617.1`: our own files | `C617.1`: age of the level file | Not used |
| Disk space | `E174.1`, `85F4.1`: check and show space before a download | Not used | Not used |
| System boot time | Not used | `35F9.1`: double tap on Shift | Not used |

**The risk in user defaults.** Reason `CA92.1` covers information that the app itself wrote. To see whether its keyboard is switched on, the app also reads `AppleKeyboards`, which iOS writes into the defaults of every app. Apple's own interface for active keyboards, `UITextInputMode.activeInputModes`, does not say which app a keyboard belongs to. Other keyboard apps read the same key. If a reviewer objects, let `ActiveKeyboards.contain` return nil: the app then learns that the keyboard is on when it opens for the first time.

## Before each submission

The whole process is in the [release checklist](RELEASE_CHECKLIST.md). For these notes:

- [ ] The numbers above match `SessionPolicy`, `SessionTimeout`, `WarmSource.preRoll` and `ResultRecord.longestLifetime`.
- [ ] A physical iPhone has done all the test steps with the build that is submitted.
- [ ] On that iPhone, Stop in the Live Activity turned off the orange indicator, and the session worked with Live Activities off.
- [ ] The build uses `coldHandoffEnabled` as these notes describe.
- [ ] For the App Store: a maintainer decided whether the keyboard test, the language model test and the live words test stay. If one goes, its text above goes too.
- [ ] Someone checked the wording of the guidelines above against [Apple's current text](https://developer.apple.com/app-store/review/guidelines/).

No iPhone has done these steps yet. Do not submit before one has.
