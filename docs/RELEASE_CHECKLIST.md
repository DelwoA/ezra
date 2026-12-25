# Release checklist

From a green `main` to TestFlight and the App Store. Copy the list into the release's pull request and tick it there.

**No iPhone has passed Part 1 yet. It blocks everything after it.**

## 1. Hardware validation on an iPhone 12

This is milestone [M0.5](MILESTONES.md#m05-hardware-validation-spike-gate), which has the question numbers, pass marks and fallbacks, plus the device checklists of M1 to M4. Use a Release build on iOS 27, with the debugger detached. Record every result with the `device-proof` skill in `docs/device-runs/`, including failures.

**Neural Engine in the background (questions 1, 2 and 10)**

- [ ] The build is signed with App Groups. If the entitlement for background inference is needed, it is approved, added to `EzraApp.entitlements` and signed too. It is not in the project today.
- [ ] 10 dictations of 10 seconds finish while another app is on screen, each within twice the foreground time.
- [ ] With Keep microphone ready at 15 minutes, the session survives 15 minutes behind other apps, and the microphone still delivers audio.

**Memory on 4 GB (questions 3, 4 and 9)**

- [ ] The first load of `small.en` stays under 75% of the launch value of `os_proc_available_memory()`. Use a model that this phone has never loaded.
- [ ] After a forced kill during loading, the next launch does not repeat the load, and offers a smaller model.
- [ ] The keyboard uses under 30 MB in steady use and under 45 MB at peak, also at the largest text size and with VoiceOver on.
- [ ] Emoji: note the memory that the [keyboard test](#how-to-run-the-keyboard-test) shows in a keyboard that has just started. Then open the emoji, scroll from the first to the last one, go back with ABC, and run the test again. The keyboard does not disappear, and both numbers are in `docs/device-runs/`. A second round adds next to nothing.

**Keyboard test**

- [ ] The [keyboard test](#how-to-run-the-keyboard-test) ran once with the app's microphone off and once with it on, and both results are in `docs/device-runs/`.

**Language model test**

- [ ] The [language model test](#how-to-run-the-language-model-test) ran once beside the speech model that the phone uses, and the result is in `docs/device-runs/`. This informs a later feature and does not block a release.
- [ ] Before anyone opens that page: the time of a cold launch right after installing, and the memory at app start, are no worse than in the build before. Compare the memory in Instruments or Xcode.
- [ ] Leave Ezra during the test, after sentence 2 has started, and come back after a minute. The page does not say that the app closed, and the result says "left the screen". Before the first answer there is nothing to save, so the page then shows the earlier result or none.
- [ ] Choose another installed speech model during the test. The test stops, the speech model loads, and a dictation works.

**Live words test**

- [ ] The [live words test](#how-to-run-the-live-words-test) ran once, and the result is in `docs/device-runs/`. It says what live words cost on that iPhone, and does not block a release.

**A long dictation**

- [ ] With live words on, speak for 5 minutes behind another app, and then once with the phone locked after the first words. Both give their text, and the live words test page shows less than 50 % of one core over 60 seconds. If Ezra was closed, the page says under "Before the app was opened" how far it came. Then look for the reason in the crash reports before anything else, with the `device-proof` skill.

**Live words**

- [ ] Dictate in Notes and in Messages, in light and in dark mode, upright and on its side, and once at the largest text size. The words are easy to read, nothing jumps, and nothing overlaps.
- [ ] X and a new dictation right after it still record at once, and only the second text arrives.
- [ ] Close Ezra by force while words are on screen, and open the keyboard in another app. No old words appear, there or in the next dictation.
- [ ] Leave the app you dictate in while words are on screen, and come back. The words of the running dictation are there again, and the sheet does not change its layout.
- [ ] VoiceOver reads the words when a finger touches them, and never by itself.
- [ ] With the clipboard history off, dictate for a minute, then run the [keyboard test](#how-to-run-the-keyboard-test). "Highest memory before the test" is under 45 MB.

**Real microphone**

- [ ] Dictations of 5, 30 and 120 seconds, in a quiet and in a loud room. No words are lost where chunks meet.
- [ ] While you dictate behind another app, try each of these: a phone call that you accept, one that you decline, Siri, another app that records, and a headset that connects and one that goes away. The keyboard says "Recording stopped" with three error haptics, and then "Text inserted", or the text is there as "Insert" when you come back. If the text only comes after you open Ezra, iOS did not let the model run without the microphone: write that into `docs/device-runs/`, because it decides what is built next.
- [ ] With calls shown as a banner (Incoming Calls, in the settings of the Phone app), one that rings and is declined does not end the dictation. With calls on the full screen, it does.
- [ ] With calls shown as a banner and a session on, but no dictation running, the iPhone still rings or vibrates for a call. If it stays silent, Ezra must ask iOS to leave the microphone alone only while a dictation records.
- [ ] After a call of more than 10 minutes, the keyboard offers the text and does not insert it by itself. In another field it offers it after a short call too.
- [ ] A muted headset does not end a dictation. The keyboard says after about 4.5 seconds that the recording stopped, and listens again once the headset is not muted. A minute without a word in a quiet room does nothing of that.
- [ ] In the live words test, the longest gap between two pieces of sound stays under 1 second over ten dictations, also on a warm iPhone. The app ends a dictation at 3 seconds. The keyboard raises its alarm at 1.5 seconds, so a gap of more than 1 second means that this time has to change.
- [ ] Ten dictations of two minutes, behind other apps and with a warm iPhone: "Recording stopped" never comes by itself.
- [ ] Music in another app goes on during a session.

**Ezra is closed in the middle of a dictation**

- [ ] Speak for a minute behind another app, and end Ezra from Xcode. Within 2 seconds the iPhone buzzes three times, also while another app records, and the keyboard says "Recording stopped" and how long the recording is. The first touch ends the buzzing, and with haptics switched off there is none. "Get the text" opens Ezra, the page shows the progress, and all of the minute arrives once, up to the last word. Note the time from the tap to the text, and then the same for 5 minutes.
- [ ] The sheet looks like its [description](UX_AND_QOL.md#when-a-dictation-stops-by-itself) in dark and light, on its side, on the narrowest iPhone and at the largest text size. The X becomes the bin and the check mark the main button without a jump.
- [ ] Later, then "Recording saved" in the bar, Throw away, and two quick taps in that place: the recording is still there.
- [ ] VoiceOver says at once that the recording stopped and how long it is, and reads every button.
- [ ] With the handoff refused by iOS, the sheet says "Open Ezra, and it writes the text", and Later is the wide button.
- [ ] The same after a swipe in the app switcher, and with the camera or a large game that takes the memory.
- [ ] After Later, tap the microphone. The sheet says "Not recording yet", and no new dictation starts.
- [ ] With a text that waits after that, open another chat and tap the microphone. Nothing is typed, and the sheet says that the last text is still waiting. Insert types it, and only Throw away and its question make room for a new dictation.
- [ ] End Ezra, and open it by its icon. The home page shows the progress, and then that the text waits. The orange dot does not come on. The keyboard offers the text.
- [ ] End Ezra while it writes the text. It does not start by itself again, and "Get the text" on the home page works.
- [ ] Lock the iPhone during a dictation, end Ezra, and unlock it after a minute. The recording is still there. Restart the iPhone with a saved recording: it is there after the first unlock.
- [ ] After the text has arrived, the folder `Library/Application Support/Recordings` is empty in the container that Xcode downloads (Devices and Simulators). It is empty too after "Throw away", and after X on the keyboard.
- [ ] In the live words test, the longest gap in the sound and the processor time are no worse than in the build before recordings were saved. Writing must not cost anything that can be heard.
- [ ] After an update of the app, a saved recording survives, and the page says that iOS prepares the model first.
- [ ] On an iPhone that had the build before, the home page says once that recordings are saved. On a new one, it does not.

**Handoff (questions 5, 6 and 8)**

- [ ] The microphone button opens Ezra from Notes, Messages and Safari, and the swipe leads back.
- [ ] The text lands in the right field, and never twice.

**Live Activity**

- [ ] It looks right on the Lock Screen and in the Dynamic Island of a newer iPhone, and counts down.
- [ ] Stop turns the orange indicator off at once, from the Lock Screen too.
- [ ] After Ezra was force-quit, it says "Session ended". The session also works with Live Activities off.

**Haptics (question 7)**

- [ ] Every event in the [haptics table](UX_AND_QOL.md) is felt, also while the app records.
- [ ] In fast typing, each key is felt when the finger lands. Subtle can still be felt clearly.
- [ ] With Sound on in iOS (Settings, Sounds & Haptics, Keyboard Feedback), each key clicks, with Full Access on and off. With it off, nothing does. If the switch has another name on this iPhone, correct it here and in `docs/UX_AND_QOL.md`.

**Look and movement**

- [ ] No edge shows between the keyboard and iOS's grey, upright and on its side: in Messages with the phone in light mode, in Messages in dark mode, and in Ezra.
- [ ] With the phone on its side, in Messages in light and dark mode, nothing of the page shows between the keys, in the gap or behind the words.
- [ ] iOS shows no microphone key of its own below the keyboard, with Full Access on and off.
- [ ] Fast typing, holding the space bar, holding e and 123 and sliding along the bar, and opening and closing the listening sheet run without a stutter on the iPhone 12.
- [ ] In fast typing with both thumbs, no bar opens above a letter by accident.
- [ ] [Split keys](UX_AND_QOL.md#split-keys): both thumbs reach every key of their half while the hands hold the phone, on the iPhone 12 and on the largest iPhone. Both G keys, V keys and space bars type, two quick taps make a full stop also with one on each space bar, and holding either moves the cursor.
- [ ] In fast typing with both thumbs across the gap, no letter is lost. A tap in the gap, or at the outer edge beside A or L, types the letter next to it.
- [ ] Turning the phone back and forth, also with the emoji or the listening sheet open, moves the keys once and without a stutter.
- [ ] "Split keys when the phone is on its side" in Customize works in both directions. With Full Access turned off afterwards, the keys stay as they were.
- [ ] The emoji are sharp, scroll without a stutter, and none is an empty box: look through all nine groups, also on the oldest iOS that a tester has. The bar with the skin tones is right above the finger, also for the first row and for the emoji that the right edge cuts. ABC, the nine symbols and delete stand in one line, in light and dark mode and with graphite keys.
- [ ] Opening the emoji makes the keyboard higher without a jump: the keys stay where they are, nothing is cut off at the top, and it is as high as before after ABC. Also in Messages, and after turning the phone.
- [ ] [Searching emoji](UX_AND_QOL.md#searching-emoji): the results keep up with fast typing. Nothing of the search ends up in the app, also when delete is held while the cross is tapped.

**Wet screen**

Do not charge the phone while its port is wet. No test has seen water, so write down everything that goes wrong.

- [ ] One larger drop on delete, in a field with some text, then type a sentence: the drop may delete until the first key is touched, and nothing more after that. The same drop on the space bar: the letters fade, the first key brings them back and types, and so does every key after it. On G: one g appears, and never a second one.
- [ ] A sentence with wet thumbs, and one with drops from a wet fingertip on the keys. A drop on delete takes nothing more once the next key is touched, nothing else is deleted, and no key stays dead.
- [ ] Dry, with both thumbs: no two letters change places in fast typing. The cursor still moves when the other thumb touches a key after the slide has begun. Holding delete, and a quick swipe on it, work as before.

**Suggested words**

- [ ] In fast typing on the iPhone 12, no key comes late and no letter is lost while the words change. Try words that the list does not know, such as names of places, because only these ask iOS's spelling checker.
- [ ] The keyboard's memory after a few minutes of typing, with and without such words, stays inside the budget above.
- [ ] "teh", "im", "recieve" and "tomor" show "the", "I'm", "receive" and "tomorrow" in the middle, in Messages, Notes and Safari. A tap on each replaces only that word.
- [ ] An unusual name from the contacts and a text replacement from iOS's settings are offered, with Full Access on and off.
- [ ] A password, an e-mail address, a web address and a number field show no words.
- [ ] The words, the orange line under a correction and the thin lines can be read in light and dark mode, and at the largest text size.

**Clipboard**

- [ ] Turn it on in Customize. A word copied in Safari is on the first card in Notes, after one question from iOS. The keyboard stays behind the question.
- [ ] After "Allow" for Paste from Other Apps in Settings, no question comes. Write down on which page of Settings the row is.
- [ ] After that, copy three words in Notes one after the other while the keyboard stays. The clipboard button is filled for a second each time, and all three are in the clipboard, in that order. Copy one more while the clipboard is open: it slides in at the front.
- [ ] Set Paste from Other Apps to Ask again, and copy two words in Safari with the keyboard on the screen. iOS asks once at most without a tap, and not a second time.
- [ ] In a field for a password that is shown, a copy does not join by itself. Write down which apps mark such a field, because most do not.
- [ ] Hold a card, slide to Delete and let go: that card is gone, and no other. Hold another one, let go, and tap Pin: it is in front with a pin. A short tap still types at once, and scrolling opens nothing. The same in the list, and with the phone on its side.
- [ ] Ten minutes of typing with the history on, with Ezra's battery use in Settings before and after. The look each second must not show.
- [ ] Six cards tapped quickly, one after the other, are all in the text, in that order and with a space between them. Undo after ABC takes back the last one.
- [ ] A card with 30,000 characters goes into Notes and into a chat without a crash or a pause longer than a second.
- [ ] The memory that the [keyboard test](#how-to-run-the-keyboard-test) shows, with 50 long copies kept and after opening the clipboard, stays inside the budget above.
- [ ] A copy that became due while the keyboard was closed is gone when the keyboard comes up, and one that becomes due on the screen goes by itself. Set the clock forward by a day to see both. A pinned copy stays.
- [ ] Copy a photo in Photos, a picture in Safari and a screenshot. Each is a card with its picture. Tap one, tap a field in Messages, and Paste brings it. Do the same once more, but close the keyboard before Paste. No tapped picture becomes a second card.
- [ ] The same number with 20 photos among the cards, after scrolling through them and tapping one of nearly 5 MB, stays inside the budget too.
- [ ] While the iPhone is locked, for example in an answer from the Lock Screen, the clipboard says that it cannot be read, and shows no copy.
- [ ] The app switcher shows no card while the clipboard is open.
- [ ] The cards, the numbers and the line below them can be read in light and dark mode, and at the largest text size.

**Accessibility**

- [ ] With VoiceOver, a suggested word says its word and what a tap does, and typing is not interrupted when the words change.
- [ ] With VoiceOver, the clipboard starts at its title with the number of copies, reads no copy by itself, and Pin, Unpin and Delete work through the Actions rotor. A copy that joins is announced without its text.
- [ ] With VoiceOver: download a model, set up the keyboard, dictate, undo, cancel and stop a session. Comma and full stop keys are read aloud, and caps lock, accents, the symbols of 123 and the skin tones of emoji work through the Actions rotor. With the phone on its side, the rows are read from left to right across the gap. Emoji are read by name, and each group can be reached.
- [ ] At the largest text size, every screen of the app can be read and used, and no text in the keyboard is cut off, upright and on its side.
- [ ] With Reduce Motion, one level bar replaces the waveform, the swipe hint stands still, and nothing in the keyboard moves or grows.
- [ ] With Bold Text and Increase Contrast, the keys stay readable.

**Restart, update and storage**

- [ ] After a restart, the first dictation works through the handoff, and the glossary and settings are still there.
- [ ] After an update of iOS, and after an update of the app, the app says that the model is prepared again, does so on screen, and does not accept a dictation until it is ready.
- [ ] After two updates of the app, its size in Settings, General, iPhone Storage has not grown by a prepared model for each. A start from the Home Screen after one from Xcode does not prepare the model again.
- [ ] With too little storage, the download is refused with the amount to free, and the model still says "Download" and not "Resume".
- [ ] With storage that fills up during a download, the message says so, and Resume works after freeing space.

## 2. The build

- [ ] `scripts/verify.sh` passes on the release commit, and so do the UI tests: `gh workflow run ui-tests.yml --ref main` runs `scripts/ui-tests.sh` on GitHub.
- [ ] The app also runs on iOS 18 and iOS 26, and the keyboard has no visible edge there either.
- [ ] The app icon looks right on the Home Screen, in Settings and in the App Store.
- [ ] `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` in `project.yml` are raised. Each upload needs a new build number.
- [ ] `Config/LocalSigning.xcconfig` holds the release team. It is not committed.
- [ ] The three bundle IDs and the App Group exist in the developer account.
- [ ] `ITSAppUsesNonExemptEncryption` is `false` in `Info.plist`. That is still right if the app uses only HTTPS from iOS and SHA-256.
- [ ] Archive for a device, then in the Organizer: Validate App. Generate the privacy report there, and compare it with the three `PrivacyInfo.xcprivacy` files.
- [ ] Run `scripts/check-privacy.sh` and `scripts/check-frameworks.sh` on the app inside the archive. The second fails if Xcode was started with `FOR_SIMULATOR`, which leaves llama.cpp out.

## 3. TestFlight

- [ ] Upload, and install the build from TestFlight on the iPhone 12. Repeat the handoff, background and Stop checks with it.
- [ ] Internal testers first, then external testers. External testing needs a beta review and the notes from [App Review notes](APP_REVIEW_NOTES.md).
- [ ] Testers use iOS 18, 26 and 27, and at least one uses VoiceOver every day.
- [ ] No crash or lost text is open.

## 4. App Store Connect

- [ ] Privacy policy URL: the public address of [PRIVACY.md](PRIVACY.md).
- [ ] App privacy: "Data Not Collected". Read the policy once more against the code.
- [ ] Support URL, description, keywords, category, age rating and screenshots.
- [ ] The description says that dictation needs a model download, Full Access, and a first switch to the app.
- [ ] Accessibility labels in App Store Connect name only what Part 1 has shown.
- [ ] The notes and test steps from [App Review notes](APP_REVIEW_NOTES.md) are copied in, and its own list is done.
- [ ] A maintainer has decided on `EzraFeatureFlags.coldHandoffEnabled`.

## 5. After approval

- [ ] Release in phases, and watch crash reports in the Organizer.
- [ ] Tag the commit, and list what changed in a GitHub release.
- [ ] Update the status in the README and the device cells in the [feature map](FEATURE_MAP.md).

If something serious goes wrong: pause the phased release, and submit a fix. An installed version cannot be taken back.

## How to run the keyboard test

The test shows whether the keyboard can record by itself on this iPhone, and how much memory it has. The Simulator cannot answer either. Use a TestFlight build, and turn on Allow Full Access.

1. Open Ezra, tap Customize, and set Keep microphone ready to 1 minute.
2. Further down, under For testing, turn on Show the keyboard test.
3. Wait until the orange dot is gone. End session does it at once: Customize, then Setup.
4. Open Notes, start a new note, and switch to the Ezra keyboard with the globe key.
5. Tap the clipboard button at the top left of the keyboard, then "…" and Test. Say a few words until the result appears, after about two seconds.
6. Tap Insert result. The text is now in the note.
7. Open Ezra, tap Customize and Setup, and tap Start session. Go back to the note within a minute, and repeat steps 5 and 6. This result says "App's microphone session: on".
8. Check that the orange dot goes away after the session ends, and that a dictation still works.
9. Send the note. It holds numbers, error codes, the iPhone model and the iOS version, and nothing that you said.

If the keyboard disappears during the test, note that too: iOS may have ended it. Record the results with the `device-proof` skill, and turn the switch off again.

## How to run the language model test

The test shows how much memory a language model needs beside Whisper, and how fast it is on the processor and on Metal. The Simulator cannot run it, and a Mac's speed says nothing about an iPhone. Use a TestFlight build and Wi-Fi.

1. Open Ezra. On the Models page, wait until the speech model in use is ready. Under Customize, Setup, end the session if one is active.
2. In Customize, under For testing, open Language model test. Tap Download, and confirm.
3. When the page says "Verified on", force-quit Ezra and open it again, so that the memory at app start is a fresh number. Wait until the speech model is ready.
4. Open the page again and tap Test here. Do not leave Ezra until the result appears. The first test after an install can say "Starting" for a while, because Metal compiles its code once.
5. Tap Copy result, and send the text. It holds numbers, the iPhone model, versions and the six built-in sentences, and nothing that you dictated.
6. Dictate once from the keyboard, to see that dictation still works after the test.
7. Delete the model on the same page if you need the space.

If Ezra closes during the test, open it and look at the page: it says so, and a result from the processor may still be there. "Started" in the result, in UTC, tells whether it is from this test. That is a result too. Record it with the `device-proof` skill.

## How to run the live words test

The test shows whether this iPhone is fast enough for live words, also behind another app, and what they cost in time, heat and battery. The Simulator can answer none of it. Use a TestFlight build.

1. Open Ezra and wait until the speech model is ready, so that loading does not count. Turn off Low Power Mode, and unplug the iPhone. Let a hot iPhone cool down first: a warm one makes fewer drafts, and one that is critically hot makes none.
2. In Customize, turn Live words off.
3. Go to Notes. Dictate the same sentences, about 20 seconds long, three times.
4. Turn Live words on again, and dictate the same sentences in Notes three more times. Do not close Ezra in between, because that drops the numbers.
5. Still with live words on, speak for a minute without a pause, and then once for 5 minutes. You can read a text aloud.
6. In Customize, under For testing, open Live words test, tap Copy result, and send the text. It holds times, numbers, error codes, the iPhone model and versions, and nothing that you said. It has room for the last ten dictations. If iOS closed Ezra in the middle of one, its last numbers are below the list, under "Before the app was opened". Copy them before the next dictation, which replaces them.
7. For the battery: write down the percentage, dictate five times for a minute with live words on, and write it down again. Then the same with live words off.

| Question | Good enough |
|---|---|
| Does iOS allow drafts behind another app? | More than 0 "behind another app", and "failed 0" |
| How far are the words behind the voice? | "Up to 14 s together": at most 2.5 s, longest at most 5 s, if "Heat" is nominal before and after. Otherwise at most 4 s |
| Is this iPhone fast enough? | No line "No more drafts with this model" |
| Does the tick wait for a draft? | "Stopping a draft ... at the tick": at most 0.15 s |
| Does the text come later? | "Text after the tick": at most 0.2 s more than for the same sentences with live words off |
| Heat | Never "critical" in the 5 minutes. "Serious" is normal after one or two |
| Could iOS end Ezra for too much work? | "Processor": at most 50 % of one core over 60 s. iOS has ended other apps at 80 % |
| Does sound arrive all the time? | "Longest gap in the sound": at most 0.3 s |
| Memory | "used": at most 30 MB more than with live words off |

The other lines and the battery have no mark. "Highest since the app started" includes loading the model. Record the result with the `device-proof` skill.
