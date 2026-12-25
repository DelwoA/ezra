# App Review notes

The text to send with a submission, and what must be true before it is sent. Everything here describes the code as it is. If a change makes a sentence wrong, change this file in the same pull request.

## Notes for the reviewer

Copy this section into "Notes" in App Store Connect.

> **What the app does.** Ezra is a dictation keyboard. The user speaks, and the text is typed into the app they are using. Speech is turned into text by a Whisper model that runs on the iPhone.
>
> **What the keyboard does, and what the app does.** The keyboard records, turns the speech into text and inserts it, all by itself. It never opens the app or any other app for a dictation. The app downloads the speech model, holds the settings and shows what the keyboard has learned. They exchange small files in a shared App Group container.
>
> **How the keyboard records.** iOS gives a keyboard extension no audio input. A `WKWebView` inside the keyboard gets one through the web standard `getUserMedia`, under the microphone permission that the user has given the app. The page is a constant text in the keyboard. It loads nothing, and its content security policy forbids every address (`default-src 'none'`). It passes the sound to the keyboard's code and to nobody else. Only public interfaces are used.
>
> **How the user stays in control.**
> - The microphone is on only from the user's tap on it until the check mark, X or 5 minutes, and only while the keyboard is on the screen. If the keyboard goes away in the middle, the recording ends about two seconds later.
> - While it is on, iOS shows its orange indicator, and the keyboard shows a listening view with a moving waveform and the time.
> - If the microphone cannot be used, the keyboard says why in one sentence and offers to try again.
>
> **What happens to the audio.** The keyboard writes the recording to a file in its own container, because iOS may end a keyboard at any moment. No other app can open the file. It has file protection (complete unless open) and is left out of backups. The keyboard deletes it as soon as the text is ready. If there is no text yet, because the keyboard was closed or something failed, the recording is kept for one day at most, so that the user can still get the text. The next time the keyboard appears, it writes the text and offers it, or deletes the recording if the day is over. The recording never leaves the iPhone.
>
> **The keyboard test.** Customize has a switch, "Show the keyboard test", which is off by default. It adds a Test button behind the "…" at the top of the keyboard's clipboard. A tap on Test tries to listen for about two seconds inside the keyboard, to find out whether iOS allows that, and shows the result and the keyboard's memory use on screen. The sound is measured in memory and dropped at once. It is never written, logged or sent, and dictation does not use this path. It ends by itself after about two seconds.
>
> **Live words.** While the user dictates, the keyboard shows the words that the speech model has understood so far. The model runs on the iPhone and works only on the dictation that the user started. The words are only shown: when the user taps the check mark, the final text is inserted and nothing else. Until the recording ends, they are also in the keyboard's own container. The switch "Live words" in Customize turns them off.
>
> **Clipboard history.** Off until the user turns it on in Customize, Clipboard. The page says what is kept before the switch, and that most passwords are kept like any other text, because apps on iPhone rarely mark them. The keyboard then adds the last copied text, link or picture when the user opens the clipboard with the button at the top left, and keeps it on the device for 24 hours. A tap inserts a text. A keyboard cannot insert a picture, so a tap puts it back on the clipboard of the iPhone, and the user pastes it. In the app the user can choose 1 hour or 7 days instead. Holding a card pins it, so that it stays, or deletes it. iOS asks the user before the keyboard may read a copy from another app. Until they have allowed that for good in Settings, the keyboard only sees that something new was copied, without reading it, and offers to add it. After that, new copies join by themselves while the keyboard is on the screen, and the clipboard button is filled for a second each time. Copies marked as secret are left out. Turning the history off erases it, with the pinned copies. Nothing leaves the device, and the app never opens a copy.
>
> **Network.** The app uses the network for one thing: downloading the models that the user chooses, from Hugging Face. The keyboard makes no network requests. There is no account, no analytics and no advertising.
>
> **Full Access.** The keyboard asks for it to read the speech model, to keep a recording until its text is ready and, if the user turns on Clipboard history, to read what was copied. Without it, the full QWERTY keyboard still works, and the microphone button and the clipboard explain what is missing. The keyboard does not send what is typed, and keeps no message. On the device it counts which words and phrases are used, and up to 32 emoji and the chosen skin tones, to offer them again. The Memory tab shows what was learned, and turns it off and erases it.

## Test steps for the reviewer

> You need an iPhone and an internet connection for step 1 only. No account is needed.
>
> 1. Open Ezra and tap Get started, then Download. The speech model downloads while you go on, and the top of the screen shows how far it is. Tap Continue and allow the microphone.
> 2. Tap Open Settings. On the page of Ezra in Settings, tap Keyboards, then turn on Ezra and Allow Full Access. If Settings opens on its first page, tap Apps and then Ezra. Go back to Ezra. iOS may have closed it, and it then opens on the same page.
> 3. Tap Next, tap the field, and switch to Ezra with the globe key. Once the top of the screen shows a tick for the model, tap the orange microphone, say something when it says "Listening…", and tap the check mark. The first text can take up to a minute, because iOS prepares the model for the keyboard. Ezra then shows its home page.
> 4. Open Notes, start a note, and switch to Ezra. It opens as a normal QWERTY keyboard.
> 5. Close Ezra in the app switcher, and go back to Notes. Tap the orange microphone and speak. The orange indicator appears, and nothing opens.
> 6. Tap the check mark. The text is inserted, and the orange indicator goes away.
> 7. Tap the microphone again, say a sentence, and go to the Home Screen without tapping the check mark. The orange indicator goes away after about two seconds. Open Notes again: the text is inserted, or waits as "Insert" above the keys.
> 8. Open Ezra, tap Customize and Clipboard, and turn on Clipboard history. Copy a word in Safari. In Notes, tap the clipboard button at the top left of the keyboard. iOS asks whether Ezra may paste from Safari: tap Allow Paste. The word appears as a card. Tap the card, and the word is in the note. Hold the card: Pin and Delete appear above it. Copy a photo in Photos and open the clipboard again: it is a card too. Tap it, then tap the note and choose Paste.
> 9. In Settings, Apps, Ezra, Paste from Other Apps, choose Allow. Copy another word in Safari, and open the clipboard in Notes. No question comes. Close the clipboard with ABC, select and copy two words in the note, one after the other, and look at the clipboard button: it is filled for a second each time. Both words are in the clipboard.
> 10. Turn on airplane mode and repeat steps 5 to 7. Everything still works.

## Guidelines that matter here

| Guideline | Question a reviewer may ask | Answer in the app |
|---|---|---|
| 2.5.1 Public interfaces | Does the keyboard get the microphone in a way that is not allowed? | It uses `WKWebView`, `getUserMedia` and the delegate method that WebKit has for this, all public. The user has allowed the microphone, and iOS shows its indicator. See the risk below |
| 2.5.4 Background modes | Is audio in the background used as intended? | Nothing uses it any more. See "Before each submission" |
| 2.3.1 Accurate notes | Are new features described specifically, and none of them hidden? | The text above, which says how the keyboard records, and names live words, the clipboard history and the keyboard test with their switches; generic notes are rejected |
| 2.5.14 Recording | Is there consent and a clear indication? | Permission text, a tap for each recording, orange indicator, listening view with waveform and time |
| 2.5.14 Recording | Does the user agree to the clipboard history, and does he see it? | It is off until he turns it on, on a page that says what is kept. A copy is added when he opens the clipboard, and appears there as a card. Once he has allowed pasting for good in Settings, new copies also join by themselves, and the clipboard button is filled for a second when one does |
| 4.4.1 Keyboards | Does it work without Full Access and without a network? | QWERTY does; dictation explains what it needs |
| 4.4.1 Keyboards | Is user activity collected only to improve the keyboard on the device? | Yes. The clipboard history is what the user turned on, stays on the device, and is erased after 24 hours, or the 1 hour or 7 days that he chose. Only what he pins stays longer |
| 4.4.1 Keyboards | Does the keyboard launch other apps? | No, and not its own either |
| 2.5.2 Self-contained apps | Does the app download code? | No. Models are data files with a fixed SHA-256, and the code that reads them is in the app. |
| 5.1.1, 5.1.2 Privacy | What is collected? | Nothing |
| 5.1.1, 5.1.2 Privacy | Is the voice stored? Does the user know? | On the iPhone only, until its text is ready, and for one day at most if there is no text yet. The permission text, the introduction and Customize say so. People who update read it once on the home page |
| 4.4.1, 5.1.1 Learned words | Does the user know that the keyboard learns? Can this be taken back? | It is on from the start, and the home page says so once, with a button to the Memory tab. That tab shows each word, lets the user change, forget or erase it, and turns learning off. Fields that say they are for passwords, codes and cards teach nothing |
| 5.1.1, 5.1.2 Privacy | Is the clipboard read without asking? Can the user take it back? | Off by default, and iOS asks as well. The reasons and the time are on the page with the switch. Switching off erases everything |

**The risk in the hidden page.** Apple documents the microphone of a web view, and says nothing about one in a keyboard. Older texts of Apple say that a keyboard has no access to the microphone. Other dictation keyboards in the App Store work like this since November 2026, and we know of no rejection. A reviewer may still object. Then `EzraFeatureFlags.dictatesInKeyboard` brings back the older way, in which the app records in the background and the keyboard opens it. That way has its own risk, because 4.4.1 says that keyboards must not launch apps other than Settings. Its notes for the reviewer are in the [history of this file](https://github.com/DelwoA/ezra/blob/889aeb9/docs/APP_REVIEW_NOTES.md).

## Privacy answers

- App privacy in App Store Connect: "Data Not Collected".
- Microphone permission text: `NSMicrophoneUsageDescription` in `App/EzraApp/Info.plist`, and in `Keyboard/EzraKeyboard/Info.plist`. iOS asks with the first one, in the app.
- Privacy policy: [PRIVACY.md](PRIVACY.md).
- Privacy manifests: the app and both extensions each have a `PrivacyInfo.xcprivacy` with no tracking and no collected data. `scripts/check-privacy.sh` compares them with the APIs in the built binaries.

| API category | App | Keyboard | Live Activity |
|---|---|---|---|
| User defaults | `CA92.1`: settings, see below | `CA92.1`: the emoji that are used often, the chosen skin tones, whether the listening sheet opens with room for words, whether the keys are split, whether they are graphite, whether they type curly quotes, which speech model is prepared, and how often loading it has not ended | Not used |
| Active keyboards | `3EC4.1`: whether our own keyboard is switched on, for the setup | Not used | Not used |
| File timestamps | `C617.1`: our own files | `C617.1`: age of the level file and of a saved recording | Not used |
| Disk space | `E174.1`, `85F4.1`: check and show space before a download | Not used | Not used |
| System boot time | Not used | `35F9.1`: double tap on Shift | Not used |

**The risk in user defaults.** Reason `CA92.1` covers information that the app itself wrote. To see whether its keyboard is switched on, the app also reads `AppleKeyboards`, which iOS writes into the defaults of every app. Apple's own interface for active keyboards, `UITextInputMode.activeInputModes`, does not say which app a keyboard belongs to. Other keyboard apps read the same key. If a reviewer objects, let `ActiveKeyboards.contain` return nil: the app then learns that the keyboard is on when it opens for the first time.

## Before each submission

The whole process is in the [release checklist](RELEASE_CHECKLIST.md). For these notes:

- [ ] The numbers above match `DictationLimit`, `DictationHost.patience` and `ResultRecord.longestLifetime`.
- [ ] The app still has the `audio` background mode and the Live Activity of the older way, and nothing uses them. A maintainer decided whether they go before the App Store: 2.5.4 allows only modes that are used.
- [ ] A physical iPhone has done all the test steps with the build that is submitted.
- [ ] On that iPhone, the orange indicator went away after the check mark, after X, and after leaving in the middle.
- [ ] The build uses `dictatesInKeyboard` as these notes describe.
- [ ] For the App Store: a maintainer decided whether the keyboard test stays. If it goes, its text above goes too.
- [ ] Someone checked the wording of the guidelines above against [Apple's current text](https://developer.apple.com/app-store/review/guidelines/).

No iPhone has done these steps yet. Do not submit before one has.
