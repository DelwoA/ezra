# UX and quality of life

This document defines how Ezra behaves for the person using it. The [architecture document](../ARCHITECTURE_AND_PLAN.md) defines how the parts work.

## Scope

| Feature | v1 | v1.1 or later |
|---|---|---|
| Microphone | Tap to start and stop, or hold to talk. The keyboard does it alone | Adjustable hold delay |
| Editing | Space bar as a trackpad, swipe on delete for a word, two spaces for a full stop | Moving by line |
| Holding a key | Accents on letters, more signs on numbers and symbols, seven symbols on 123, skin tones on emoji | Menus for other buttons |
| Undo | Last insertion | History |
| Glossary | Exact replacement after transcription | Hints to the Whisper model |
| Spoken commands | "New line", "new paragraph" | Brackets, dashes and other symbols |
| QWERTY | Three layers, a last row and a pad of digits that [follow the field](#keys-that-follow-the-field), curly quotes and dashes, shift, capitals that come by themselves, repeat delete, globe, two halves with the phone on its side, the user's text replacements, "I" for "i" | Autocorrect, swipe typing |
| Suggested words | Three above the keys, in English: completions, corrections and next words. A tap types one. Quiet while the user writes another language. An emoji at the right for a word that has one. [Learns](#what-the-keyboard-learns) words, pairs and phrases from the user, in any language | Word lists of other languages |
| Emoji | All that this iOS can draw, the ones used most, skin tones, search in English | Search in other languages, two people with two skin tones |
| Clipboard | What was copied, kept for 24 hours, as cards or as a list. A tap types one, and holding one pins or deletes it. New copies join by themselves once iOS does not ask. A tap on a picture gets it ready for Paste. Off until the user turns it on | Search |

## The app and the keyboard

The keyboard is the product, and it dictates by itself: the app can be closed. The app sets the keyboard up and holds the models, and has no recorder of its own. The first launch shows an [introduction](#onboarding), and after that there are four pages:

| Page | What is there |
|---|---|
| Home (opens first) | One line that says whether dictation works. If something is missing, one row names the first thing and has a button for it. A dictation without a text has a [card](#when-ezra-is-closed-in-the-middle). Below, a field to try the keyboard, and four small ticks: Model, Mic, Keyboard, Full Access |
| Models | Storage used, and a card for each model: size, language, relative speed and accuracy, memory it needs, and which one is recommended for this iPhone. Download, Pause, Cancel, Resume, Repair, Use and Delete |
| Memory | [What the keyboard has learned](#memory), with a way to change, switch off and erase it |
| Customize | Colours, live words, filler words, the glossary, the [clipboard history](#clipboard), switches for [graphite keys](#look), [split keys](#split-keys) and [curly quotes](#curly-quotes-and-dashes), haptics and their strength, the permission for the microphone, a privacy summary, spoken commands, a switch for the keyboard test, the introduction once more, the version. Setup leads to a page with every step in detail |

Each page ends 16 points above the floating tab bar, so the bar never covers a button or text. In landscape, while the keyboard is up, the home page shows only the field with two lines, because the title and the keyboard leave less than 100 points between them.

## Keyboard views

The extension is UIKit only. It shows the keys, or in their place the emoji, the clipboard or one of the two sheets of a dictation. All of them lie on one deep grey surface, described under [Look](#look).

### Keys (default)

```
+------------------------------------------------+
| [clip]  "tomor" |  tomorrow  |  and      (mic) |
|  q   w   e   r   t   y   u   i   o   p         |
|    a   s   d   f   g   h   j   k   l           |
| [shift]  z   x   c   v   b   n   m   [delete]  |
| [ 123 ] [emoji]  [            ]   [   <-   ]   |
+------------------------------------------------+
```

- Letters, numbers (`123`) and symbols (`#+=`), with shift, caps lock (double tap), space, return and repeat delete.
- A pressed letter shows larger above the finger, on a tile of its own.
- In the last row, 123 and the emoji key are on the left, Return is on the right, and the space bar between them is the widest key. On an iPhone with a home button, the globe is left of 123 and the space bar gets narrower. Return stays where it is. Each key of this row reacts on at least 44 points, however narrow the iPhone is.
- That is the last row in a field for text. Others have [keys of their own](#keys-that-follow-the-field).
- The emoji key is beside 123 on every layer. See [Emoji](#emoji).
- Holding delete removes one more character after half a second, then ten a second, and after 20 of them, about two and a half seconds, whole words. A quick swipe to the left that starts on delete removes one word. A space ends a word, and so do a hyphen, a dash, a slash, a dot and an underscore: "well-known" goes in two steps.
- Holding the space bar for 0.3 seconds turns it into a trackpad: slide to move the cursor, one character for every 9 points. A quick finger takes it further, up to almost four times as far, so that the start of a line is one slide away. The letters fade meanwhile, the space bar says "Slide to move" in orange, and no space is typed. Until the cursor has moved, [another finger on a key](#water-on-the-screen) ends the trackpad.
- Holding a letter that has accents, or 123, opens a bar above it. See [Holding a key](#holding-a-key).
- Two quick spaces after a word type a full stop and a space.
- A space, Return or a mark writes out the user's text replacements, and "I" for a single "i". See [What the keyboard writes by itself](#what-the-keyboard-writes-by-itself).
- Return shows what it does with a symbol, the same as on Apple's keyboard: an arrow back for a new line, a magnifier to search, an arrow up to send, an arrow to the right to go or join, a check mark for done, an angle for next, a phone for an emergency call. It is orange where it sends, searches, goes somewhere or is done. VoiceOver says the word. Where the app asks for it, Return is grey while the field is empty. It then does nothing, and the finger feels nothing.
- Quotes come out [curly](#curly-quotes-and-dashes), and two hyphens become a dash.
- Shift [turns itself on](#capitals-and-shift) where a sentence starts.
- [123 changes the keys](#123-and-abc) when the finger lands, and one slide types a symbol.
- The key for money has the sign of the region that is set on the iPhone, if there is one that people write: € in the euro area, £, ¥, ₩, ₽, ₹, ₺ and six more. Everywhere else it is $. The dollar is then on #+=.
- The bar above the keys has the button of the [clipboard](#clipboard) on the left and the orange microphone on the right. Neither ever moves. Between them are three [suggested words](#suggested-words). When there is a reason, Undo or a waiting dictation takes the first place, or one short message takes all three. "Recording saved" is wider than one place: beside it two words stay where each still gets 56 points, and otherwise the best guess alone.
- iOS leaves out its own microphone key below the keyboard, because the keyboard says that it has one (`hasDictationKey`). It does so also without Full Access, when Ezra's microphone can only say what is missing.
- The ways into the app and the keyboard test are not in the bar. They are behind the "…" at the top of the clipboard.
- The space bar is empty, as on Apple's keyboard. VoiceOver says "space".
- The keys must work without Full Access and without a model. App Review guideline 4.4.1 requires this.
- The globe key appears when `needsInputModeSwitchKey` is true.
- Keys never gain a hidden second job, such as holding Return to dictate. Guideline 4.4.1 forbids it. What a held letter or 123 offers is typing: characters, and nothing else.

### Capitals and shift

Shift works as on Apple's keyboard. `ShiftState` in `EzraFormatting` decides when it is on, and `InsertionSpacing` where a sentence starts, for the keys, the suggested words and a dictation alike.

- **By itself,** shift is on at the start of a field, on a new line, and after a full stop, question mark or exclamation mark with a space. A quotation mark, a bracket or an emoji there is no first word, so the letter after it is the capital. "e.g. ", "3.5" and "example.org" start no sentence. Other abbreviations do, such as "Dr. " and "approx. ".
- **The field decides:** some want a capital on each word, some want only capitals, and some want none. Fields for web and e-mail addresses and for passwords never get one.
- It follows the text: a deleted full stop, Return, a moved cursor, another field, a suggested word, a dictation, a copy and Undo. Where iOS does not say what is in front of the cursor, there is no capital.
- **One tap takes the capital back,** and it stays away until the text or the cursor changes.
- **A single shift** is for the next letter. It ends with a space, delete, Return or a moved cursor too.
- **Two quick taps** lock it, also when shift was on already. Caps lock ends with a tap, when the letters come back from the numbers, the emoji, the clipboard or a dictation, and in another field.
- **Slide** from shift to a letter for one capital. **Hold** shift with one finger, and all letters that another one types are capitals. Only lifting the finger from shift takes a capital back, not landing on it.
- iOS does not tell a keyboard whether the user has turned Auto-Capitalization off in Settings. Ezra has no switch of its own for it yet.
- Shift that turns itself on is not felt, and VoiceOver says nothing. Its key says "selected".

**What a key costs.** The text is in another process, so the keyboard asks for it as rarely as before: once with each key, and once more when iOS reports the change. What follows from its own keys, it works out itself. So shift is right before the next finger lands, and a report that still has the text from before the last key changes nothing for 0.2 seconds.

### 123 and ABC

- 123 changes the keys when the finger lands. After a tap they stay.
- **Slide** from 123 to a symbol and let go: it is typed, and the letters are back. Sliding back to 123 types nothing.
- **Hold** 123 with one thumb and tap symbols with the other: when the first thumb lifts, the letters are back. The thumb on 123 has to do that within 0.35 seconds of landing, because a finger that rests there opens the [Row](#holding-a-key). The letters are then back behind it.
- #+= and ABC work the same, and lead back to the keys that were there before. They have no Row, so there is no hurry.
- **After** a space, Return or an apostrophe, and in another field, the letters come back by themselves. In a [field for numbers](#keys-that-follow-the-field), 123 comes back instead, also from #+=.
- **Two quick thumbs:** if the next finger lands before the last one has lifted, it means the keys that come back, so "don't" does not become "don'5". The keys never change under a finger that still has to type.
- A finger that moves less than 9 points on 123 or shift has only tapped.
- Below the emoji and the clipboard, ABC waits until the finger lifts.

### Keys that follow the field

The app says what its field is for, and the keys follow, as on Apple's keyboard. `FieldKind` in `EzraFormatting` holds the kinds, and `KeyLayout` the rows. The places and widths were measured on an iPhone 12 Pro Max with iOS 27.3.

| Field | Last row of the letters |
|---|---|
| Text | 123, emoji, space, Return |
| Web address | 123, emoji, ".", "/", ".com", Return. No space bar |
| Address or search in one | 123, emoji, space, ".", a narrower Return. The "." stays on 123 and #+= |
| E-mail | 123, emoji, space, "@", ".", Return |
| Names and tags, as on Twitter | 123, emoji, space, "@", "#". No Return, which is on 123 |
| Numbers and signs | It opens on 123, with a wider ABC and no emoji key |
| Only digits, or digits with a decimal sign | A pad, see below |

- **123 and #+=** have the ordinary last row, except in a web search.
- **".com"** is typed at once, always in small letters. Holding it opens the [Row](#holding-a-key) with other endings: that of the region set on the iPhone, .us, .edu, .org and .net, with .com above the finger. Holding "." in an e-mail field opens the same Row. Endings in other scripts are left out.
- **Holding "."** in a web address makes the keys a trackpad, because that field has no space bar. "@" only shows its letter.
- Nothing adds a space or a capital after ".", "/", "@" or ".com".
- **With a globe,** the other keys of the row get narrower, Return first, but each still reacts on 44 points. No key has to go, even on a screen of 320 points. In a web search the "." is 2 points wider than Apple's for the same reason.
- **On its side,** the [two halves](#split-keys) and the gap stay as they are. The extra keys are in the right half, between the gap and Return, each as wide as a letter. The space bar there gets shorter, and in a web address ".", "/" and ".com" take its place, while the left half keeps its own.
- **Another kind of field** changes the keys while the keyboard stays. A finger that is down at that moment types nothing. The emoji close if the new field has none. The [search for emoji](#searching-emoji) always has plain letters.

**The pad** has the digits 1 to 9 and 0 in three columns, with the letters of a phone below 2 to 9. It is as high as the other keys, so nothing moves. Delete is at the bottom right and has no shape of its own. The place at the bottom left is empty, or has the decimal sign of the region. The globe goes there too, and shares it with the sign. The bar above stays, with the microphone, and a dictation goes in as it always did.

- On its side the pad would have its middle column in the gap, where no thumb reaches. So the keys there are 123 in two halves.
- iOS shows its own pad for phone numbers. If it ever leaves that to other keyboards, ours has "+" at the bottom left, and "*" and "#" when that is held.

### Curly quotes and dashes

The keys type what Apple's keyboard types with Smart Punctuation on. `SmartPunctuation` in `EzraFormatting` holds the rules.

| Before the cursor | `"` | `'` | `--` |
|---|---|---|---|
| Nothing, a space, a new line, an opening bracket, a hyphen or a dash | “ | ‘ | A long dash |
| A letter or a mark | ” | ’ | A long dash |
| A digit | ” | ’ | A short dash |
| “ | ” | ‘ | A long dash |
| ‘ | “ | ’ | A long dash |

- The second hyphen turns both into the dash at once. One more stays a hyphen, and so does each in a line of hyphens that is there already.
- **Delete** then takes one character: the dash, or the quote. It does not bring the hyphens back.
- **Where:** in text, names and tags, and a web search, if the app has not switched it off for the field. Never in web and e-mail addresses, fields for numbers, passwords, codes and user names. In a field that asks for plain characters (`.asciiCapable`), only if the app asks for them.
- **The keys show it.** `"` and `'` are slanted where they type curly quotes, and straight where they type straight ones.
- **Holding** `"` or `'` offers all kinds. The straight one is above the finger, and is typed as it is. Holding a hyphen offers the dashes.
- An apostrophe leads back to the letters as before. "I’m", names and text replacements work with either kind, and suggested words have the kind that the keys type.
- **The switch** is "Smart punctuation" under Customize, on by default. iOS does not tell a keyboard what the user chose in Settings. The keyboard remembers it, so without Full Access it does what the app said last. Dictated and pasted text is not touched.

### Split keys

```
+--------------------------------------------------------------------+
| [clip]    "tomor"    |     tomorrow     |     and            (mic) |
|  q   w   e   r   t                              y   u   i   o   p  |
|    a   s   d   f   g                          g   h   j   k   l    |
| [shift]  z   x   c   v                    v   b   n   m   [delete] |
| [123] [emoji] [           ]            [           ] [     <-    ] |
+--------------------------------------------------------------------+
```

With the phone on its side, the letters, numbers and symbols stand in two halves, so that both thumbs reach them. `SplitKeys` in `EzraFormatting` decides where each key is.

- Each row starts about 20 points further in than the row above it, and the right half is the mirror of the left one. So the gap is a staircase in the form of a V. On an iPhone 12 Pro Max, where iOS gives the keyboard 692 points, it is 166 points wide in the first row and 44 in the last.
- G and V are on both sides, because either thumb may type them, and each half has a space bar. Both space bars do everything: they type, turn into the trackpad when held, and make a full stop with two quick taps, also with one tap on each. The one that is held says "Slide to move".
- No touch between the keys is lost. In each row the gap belongs to the two keys beside it, half each. The space to the left of A belongs to A, and the one to the right of L to L.
- Numbers and symbols have the same places as the letters. A few more symbols fill those of the second G and V.
- The bar at the top, the suggested words, the emoji, the clipboard, the listening sheet and the messages stay in one piece. Upright, nothing changes.
- **The switch** is in Customize: "Split keys when the phone is on its side". It is on by default. Off, the keys stand in one piece, as wide as the keyboard. The keyboard remembers the choice, so without Full Access it does what the app said last.
- Every letter reacts on at least 36 points. In a view of less than about 514 points there is no room for that and a gap, so the keys stay in one piece. No iPhone on its side is known to be that narrow.

### Holding a key

The Row is one straight bar of items above the held key. `HoldMenu` in `EzraFormatting` decides where it is and what each step of the finger means, and `HoldRowView` draws it. The keyboard has one, and every key that opens a menu uses it. An item can also be a word with a symbol, as over a card of the [clipboard](#clipboard): then nothing is chosen at first, and letting go without a slide leaves the bar open.

- It opens after 0.35 seconds, inside the keyboard. The rest of the keyboard goes to half its strength.
- Sliding moves the highlight. Only the sideways position counts, because the finger is on its key, below the bar. Letting go chooses.
- More than one item past an end of the bar, or more than 96 points above or below its middle, nothing is highlighted. A finger that landed low on a card may go 24 points lower than where it landed. Letting go there chooses nothing, and coming back highlights again.
- **Letters:** 18 of them have accents, the same as on Apple's keyboard and in its order: a, c, d, e, g, h, i, k, l, n, o, r, s, t, u, w, y and z. The longest bar, that of A, has 12 items. Each is 30 points wide on a phone of 375 points, and 26 on one of 320. The plain letter is above the finger and highlighted from the start, so holding a letter and letting go types it once. The accents keep one order, and near the left and right edge the plain letter moves instead. Capitals follow shift, which then ends as after any letter. ß stays ß, because its capital would be two letters, and ı stays ı, because its capital is the plain I beside it. Any other letter is typed when the finger lifts, however long that takes.
- **123:** full stop, comma, question mark, exclamation mark, @, hyphen and apostrophe. Nothing is highlighted until the finger moves by 9 points. Sliding to a symbol and letting go types it, and the letters stay. Letting go without a slide leaves the bar open: a tap on a symbol types it, and a tap beside the bar closes it. A short tap on 123 still shows the numbers.
- **Web addresses:** a held ".com", and the "." of an e-mail field, offer [other endings](#keys-that-follow-the-field) on places of 60 points.
- **Numbers and symbols:** twelve of them offer more, such as ° on 0, longer dashes and • on the hyphen, … on the full stop, ¿ on the question mark, ≈ and ≠ on =, and curly quotation marks. The key for money has the other currencies. They work like a letter with accents, and the numbers stay, except after an apostrophe.
- **Fast typing:** if a letter is held so long that its bar opens, the next finger on the keys first types what is highlighted, and then its own key.
- If iOS takes the touch away, or the keyboard goes, the bar closes and types nothing. If the phone turns, the bar closes too, and the finger goes on as on any key: it types one character when it lifts.
- **Split keys:** the bar is above the key that is held, also for a key beside the gap, where it lies over the gap.
- **Emoji:** hands and people have skin tones. See [Emoji](#emoji).
- The microphone has a [hold of its own](#recording), also without one.

### Water on the screen

To iOS, a drop of water is a finger like any other, and nothing says "wet". So a finger that only rests must not go on deleting while others type, or keep them from typing. `Fingers` in `EzraFormatting` decides what each finger on the keys means.

- **On delete:** the repeats stop for good when another finger lands on a key, because nobody holds delete and types. The resting finger then takes no word either when it moves away. They also stop when a dictated text goes in, or a drop would delete what was just inserted.
- **On the space bar:** if the trackpad has not moved the cursor yet, it ends when another finger lands on a key, and that key counts. Once the cursor has moved, other fingers do nothing until the one on the space bar lifts.
- **On shift:** all letters are capitals until the drop goes, because nothing can tell it from a finger that holds shift.
- **On a letter:** the letter is typed once, when the next finger lands. Nothing can tell it from a real one in time.
- If iOS takes one touch away, that finger types nothing, and the others go on.
- Two fingers that iOS reports together type in the order of their times.

What no keyboard can repair: a touch that the screen does not report, a finger whose place the water has moved far, and a drop that looks like a short tap. So Ezra does not promise that typing works in the rain. Three limits of these rules:

- A drop that stays on delete deletes like a held finger, after about two and a half seconds whole words, until another finger lands on a key, a dictated text goes in or the drop goes. One that goes at once takes one character.
- The suggested words, the emoji and the cards of the clipboard are not keys. A tap on one of them does not stop a drop on delete.
- A drop that rests on 123 opens the bar of symbols, and the next tap goes to the bar and not to a key.

### Emoji

```
+------------------------------------------------+
| (magnifier)  Search Emoji                      |
|  1   5   9   13  17  21  25  2                 |
|  2   6   10  14  18  22  26  3      -->        |
|  3   7   11  15  19  23  27  3                 |
|  4   8   12  16  20  24  28  3                 |
|  ABC  (clock) face dog food ... flag   delete  |
+------------------------------------------------+
```

- A tap on the emoji key puts all emoji in place of the keys and of the bar above them. ABC leads back to the letters.
- **Sizes** are those of Apple's keyboard, measured on an iPhone 12 Pro Max with iOS 27.3. The emoji are one list that scrolls sideways, in four rows, filled column by column. A face is 35 points wide, and it is about 54 points to the next one in both directions. That is the same on every iPhone, and the last column is cut where the screen ends.
- **The keyboard is higher** while the emoji are open, as Apple's is: 306 points for the field, four rows and the last row, and 252 with the phone on its side, where there are three rows. So the emoji have the same size everywhere. A search needs 12 points more on wide iPhones, 4 on the others and none on its side, because the letters stay where they always are on the screen.
- A tap types the emoji at once, and the panel stays open. Delete works as on the keys: held, or with a swipe to the left.
- **Frequently used** is the first page, behind the clock. Each use gives an emoji one point, and takes 2% of the points that all of them have. So a favourite stays in front of a few new ones, and what is no longer used goes back step by step. The order is made when the panel opens and after a search, and stays while the panel is open, so that quick taps do not miss. Until 32 were used, well known ones fill the page.
- **Where it opens:** on the first page, or on the smileys if no emoji was used yet. While the keyboard stays open, the panel comes back where the user left it.
- **Groups:** Smileys and People, Animals and Nature, Food, Activity, Travel, Objects, Symbols and Flags. The order inside them is Unicode's, with two exceptions, so that people find them where Apple's keyboard has them: the hearts begin the symbols, whose sign is a heart, and the three monkeys that see, hear and say nothing follow the monkey. The list shows no titles.
- **The last row** has ABC, nine symbols and delete in one line, without the shape of a key, white in dark and black in light, with ABC and delete a little quieter. The symbols are those of iOS that come closest to Apple's. It is the same with graphite keys. A grey circle marks the group on screen. A tap on a symbol goes to its group at once, without scrolling past the others. On an iPhone, nine symbols have about 35 points each, so a finger can also slide along them and feels each step.
- **Skin tones:** holding a hand or a person opens the same bar as a held key, with yellow and the five tones. What a tap types is above the finger and highlighted from the start. The chosen tone stays with that emoji. Two people always get the same tone.
- **Which emoji:** all of Unicode's Emoji 18.0, without those that this iOS has no picture for. The list is in `EzraFormatting/EmojiData.swift`, and `scripts/update-emoji-list.py` writes it. What came after iOS 18.0 is marked there, and only for those the keyboard asks iOS when the panel opens. The newest ones then appear with an iOS update, without an update of Ezra.
- The keyboard remembers at most 32 emoji with their points, and the tones of at most 60, in its own storage. What build 6 stored is still read. This works without Full Access, and the app cannot see it.
- The emoji do not follow the text size, because they are pictures. ABC and the symbols do, as far as there is room, and get heavier with Bold Text.
- The globe is not here. ABC leads back to it.
- When the phone turns, the panel stays at its place. When the keyboard goes or a dictation starts, the panel closes.

#### Searching emoji

```
+------------------------------------------------+
| (magnifier)  red hea|                      (x) |
|  what was found, in a row that goes on  -->    |
|  q   w   e   r   t   y   u   i   o   p         |
|    a   s   d   f   g   h   j   k   l           |
| [shift]  z   x   c   v   b   n   m   [delete]  |
| [ 123 ] [emoji]  [    Ezra    ]   [  done  ]   |
+------------------------------------------------+
```

A tap on the field brings the letters back in place of the groups, with one row of emoji above them. The field moves up by the few points that the keyboard grows. `OwnField` in `EzraFormatting` says what a key changes in the field, `EmojiWords` finds the emoji, and `SearchFieldView` and `EmojiPanelView` show them. The field alone holds the text and the cursor.

- **The row** changes with each letter. Without a word in the field, it has the ones used most. The emoji are as large as in the panel and about 56 points apart. The last one on the screen is cut in half, which shows that the row goes on.
- **A tap** on a result types it into the app at once, where the cursor is, and the search stays open for the next one. Holding one opens the skin tones, and the chosen tone is remembered as in the panel.
- **Nothing found:** the row says "No emoji found".
- **All keys write into the field** and never into the app: letters, accents, numbers, symbols, space, and delete, also held or with a swipe. They write at the cursor and replace what is selected. The held space bar moves the cursor. Capitals do not matter, and shift does not turn itself on. There are no suggested words, no automatic full stop, no Undo and no microphone in that time.
- **The field is a text field of iOS** (`UITextField`), so a finger does in it what it does everywhere: a tap or a drag puts the cursor somewhere, a hold shows the loupe, two taps select a word and three everything, and the menu has Cut, Copy, Paste, Select and Select All. The other commands of iOS, such as Translate and AutoFill, are left out, because they open a page and a keyboard has no room for one. Nothing is corrected, underlined or completed.
- **Its text** has one line and at most 60 characters. Of a longer paste, only the beginning goes in, and line breaks become spaces.
- **If iOS takes the focus away** while the search is open, the next key brings it back, with the cursor at the end.
- **Copy and Cut** put the text on iOS's clipboard, like everywhere else. If the [clipboard history](#clipboard) is on, it adds that text like any other copy.
- **Without Full Access** the field is only drawn, as in build 6: it has no cursor to move, no selection and no menu, everything happens at the end of the text, and a held space bar types a space. The reason is that on some versions of iOS a keyboard without Full Access crashes when a text field in it gets the focus.
- **Ways out:** the cross empties the field, and closes the search if the field is empty. The emoji key closes it at once. Both lead back to all emoji, at the place of before. Return is orange, shows a check mark and leads to the letters, to go on writing. ABC only brings the letters back from the numbers.
- Another field, another app, a dictation or a lost keyboard ends the search. Nothing that was searched for is kept or logged.

**How it finds.** Each typed word has to begin a word of the emoji, in any order: "red hea" finds the red heart. Capitals, accents and signs do not matter. The words are Unicode's, in English, and a few that Unicode does not have, such as "usa". Flags are found by the name of the country. The order is:

1. Whole words before the beginnings of words.
2. Emoji that the user uses, and about 150 well known ones, before all others. Without this, "love" would begin with a love letter.
3. Words of the emoji's name before its other words.
4. The ones used most, then the well known ones, then the order of the panel.

`scripts/update-emoji-list.py` writes the words to `emoji-en.txt`, one file for each language. The keyboard goes through the whole file with each letter, which took less than 1 millisecond on a Mac and has not been measured on an iPhone.

### Clipboard

```
+------------------------------------------------+
|  Clipboard                     [delete]  [...] |
|  +------------+ +------------+ +------------+  |
|  | the start  | | another    | | a link     |  |
|  | of a copy  | | copy       | |            |  |
|  | Just now   | | 4 min      | | 2 hr    [1]|  |
|  +------------+ +------------+ +------------+  |
|  more cards, which scroll up and down          |
| [ABC]  Kept for 24 hours         [<-] [delete] |
+------------------------------------------------+
```

A tap on the clipboard button puts what was copied in place of the keys and of the bar above them. ABC leads back. `ClipboardKeeper` in `EzraIPC` decides when the keyboard looks at iOS's clipboard and what the panel shows, `ClipboardClient` what may be read and kept, and `ClipboardView` draws it.

- **One tap types a card** at the cursor, and the panel stays for the next one. Nothing is copied again, and nobody has to choose Paste. Each tapped card gets a number, which says in which order the texts went in. The line below counts them.
- **A picture** fills its card, with its age on a dark edge at the bottom. In the list it is small at the left, beside the word Photo. iOS lets a keyboard type text only, so a tap puts the picture on iOS's clipboard. The card gets an orange ring and no number, and the line below says "Tap the field, then Paste". The ring goes when something else is copied, because Paste would bring that. Ezra does not collect its own picture again.
- **Fits in:** in a field for sentences, a copy gets the spaces it needs around it. Elsewhere, such as in a field for a web address or a code, it goes in as it was copied. Its letters never change. Where Return would send or search, a line break in a copy becomes a space.
- **Undo** is in the bar after ABC. It takes back the last card, if the text around it is unchanged. A copy of more than 2,000 characters has no Undo, because the keyboard can only delete one character after the other.
- **Cards** are the pinned ones first, then the others, each with the newest first. Three are beside each other, and four or more with the phone on its side. Each shows up to three lines and how old it is, longer texts also how many words they have if the line has room for it, and links a small symbol. With the accessibility text sizes there is one card in each row.
- **As a list,** if the user has chosen that in the app, each copy has a row as wide as the keyboard, also with the phone on its side: two longer lines of text, and beside them how old it is and how many words it has. Three rows fit upright. The number of a tapped row takes the place of its words. The panel changes as soon as the choice reaches the keyboard. With the accessibility text sizes a row looks like a card, because beside the facts there would be no room for the text.
- **Holding a card** opens the [Row](#holding-a-key) above the finger with Pin, or Unpin, and Delete. Slide to one and let go, or let go and then tap it. A tap beside the bar closes it, and a finger that starts to scroll opens nothing. The held card stays as it is and everything else goes to half its strength, because the finger covers the card and the user has to see which one it is.
- **A pinned card** has a small orange pin and the word Pinned where the others say how old they are. It has no time. The keyboard keeps at most 20, and says on the line below when one more does not fit. An unpinned card is the newest of the others, and its time starts again.
- **What is added:** opening the clipboard adds the last text, link or picture that was copied. If text and a picture were copied together, the text counts, unless it is only a link. The keyboard also looks for a newer copy once a second, from the moment it comes on the screen until it goes, but not behind the listening sheet. While iOS may ask, it only offers the copy, on the line below the cards: "New copy. Add it". Once a read has shown that iOS does not ask any more, new copies join by themselves, also with the clipboard closed. While the history is off, it does not look at all.
- **The sign:** when a copy has joined by itself, the symbol of the clipboard button is filled for a second. If something else is in place of the bar then, such as the emoji, it is filled as soon as the bar is back. In the open clipboard, the new card is the sign.
- **Nothing moves under a finger.** While a finger is on the cards or the Row is open, a new or erased copy waits until it has gone. Otherwise the user would tap or delete another card than the one he aimed at.
- **In a private field** nothing joins by itself: one that says it is for a password, a code or a card. The copy is offered instead. Most fields do not say what they are for, so no text promises this.
- **iOS asks** before the keyboard may read what was copied in another app. The question comes over the panel, and the cards that are there already can be used right after it. A second tap never brings the question twice. If a read took so long that iOS probably asked, the line offers the page that says how to stop it.
- **What is not added** is said on the same line: a copy marked as secret, a text that is too long (more than 30,000 bytes), a picture that is too large (more than 5 MB or more than 4 million pixels, for JPEG and HEIC 50 million, for GIF 2 million) or cannot be opened, and anything but text, links and pictures. So is a copy that iOS refused, that could not be saved, or for which the pinned pictures leave no room, and a tap then tries again.
- **24 hours, 50 copies,** and 20 pinned ones. Pictures count like texts, and all of them together have at most 100 MB: the oldest one that is not pinned goes first. The user can choose 1 hour or 7 days instead, and the line below the cards says which. While the keyboard is on the screen, a copy goes at the moment it is due. Otherwise it goes the next time the keyboard or the app is opened. Without Full Access, only the app can erase it.
- **At the top** are a button that deletes everything that is not pinned, after one more tap on Delete, and the "…". If there are pinned copies, the question is "Delete all but pinned?", and with nothing else left the button is gone. The "…" opens the ways into the app: its settings and the glossary. While the keyboard dictates by itself, it opens no app, and these two are gone. With "Show the keyboard test" on in Customize, it also has Test, and the other two show only their symbols, so that every button stays at least 44 points wide on a screen of 320 points. See [Keyboard test](#keyboard-test).
- **The "…" is also there while the history is off,** if there is anything behind it. Without Full Access it is not, because iOS then does not let the keyboard open the app, and nothing behind it could work.
- When the keyboard goes, a dictation starts or the user opens a page of the app, the panel closes. When the phone turns, it stays.

| Instead of cards | When | What the user can do |
|---|---|---|
| "Nothing here yet." | The history is on and empty | "Copy something while this keyboard is open, or just before you open it." |
| "Clipboard history is off." | From the start, until the user turns it on | The line below says where the switch is in the app. If the keyboard may open the app, one button opens that page. It does not turn anything on by itself |
| "The clipboard needs Full Access." | Full Access is off | The way through Settings, in words |
| "The history cannot be read now." | For example while the iPhone is locked | Unlock it |

**The page in the app** (Customize, Clipboard) says what is kept before the user can turn it on, and that most passwords are kept like any other text, because apps on iPhone rarely mark them. It has the switch, cards or list, how long copies stay, Clear all, and the way to stop iOS from asking. Turning the history off erases it with the pinned copies, after a question. So does Clear all. A shorter time erases what is older, also after a question. The page never shows a copy and does not say how many there are, because the app never opens them.

### Suggested words

The middle of the bar has three places, always equally wide, with a thin line between them. Nothing moves when the words change: the new ones fade in where the old ones were. `WordSuggester` in `EzraFormatting` decides which words stand there, `SuggestedWord` what a tap does to the text, and `WordRow` draws them.

| When | Left | Middle | Right |
|---|---|---|---|
| While typing | The word as typed, in quotation marks if it is not a known word | The best guess: the finished word, or a correction with an orange line under it | The second guess, or a word that may come next |
| After a space | Second | The most likely next word | Third |
| Start of a field or a sentence | "I" | "Thanks" | "The" |
| After a dictation | Undo | The most likely next word | Second |

- **The best guess** is in the middle, heavier and in the colour of text. The other two are grey. Beside Undo no word stands out, because each of the two is only a guess. If nothing longer fits the finished word, it stands in the middle itself.
- **A tap** replaces the word in front of the cursor, or adds the next word, and types a space. It never changes the text after the cursor. If a space is there already, the cursor moves past it instead.
- **The space it typed** gives way: a full stop, comma or other mark closes up to the word, and a space bar tapped out of habit adds no second one. Two quick spaces still make a full stop.
- **Nothing corrects itself**, apart from [two small things](#what-the-keyboard-writes-by-itself). A word that was typed stays as it is until the user taps another one.
- **A phrase** that the user often writes has its rest at the right: after "please let" stands "me know if". A tap types all of it. If it does not fit, the dots are in the middle, because the beginning and the end say more.
- **No words** while text is selected or the cursor is inside a word. The places stay empty then, and do not move.
- **Fields that ask for no help** get none, and the bar is empty as before: autocorrection or spell checking off, web and e-mail addresses, numbers, user names, passwords and codes. Undo then stands alone in the middle.
- **Priority:** a message covers all three places for its four seconds. Undo and a waiting dictation need only the first, with one word: "Undo", "Insert", or "Again?" if the text may already be there.
- **Capitals** follow shift, caps lock, what was typed, and the start of a sentence, unless the field switches capitals off or the user has just taken the capital back. "Monday", "iPhone" and "I'm" keep their form.

#### The emoji of a word

A word or a name that stands for an emoji brings it along, at the right of the bar: "check", "birthday", "thumbs up".

| Text | A tap on the emoji gives |
|---|---|
| `check` | The emoji in place of the word |
| `check ` or `check! ` | The emoji after it |
| `thumbs up` | The emoji in place of both words, because they are one name |

- **The right place** is the only one it takes, also beside Undo and in the quiet bar. Two emoji stand there if each has 44 points, and one if not. Beside "Recording saved" on a small iPhone there is no right place, and so no emoji.
- **Whole words only.** "chec" and "checke" have none, so nothing flickers while a longer word is typed. Capitals and accents make no difference, but a country needs its capital: "Turkey" is the flag and "turkey" the bird. The longest name wins: "broken heart" before "heart".
- **It goes** with the next letter, a comma, or a second space. A word behind "@", "#", "/" or "-" has none, because it is a part of something else.
- **The space** after it is that of a suggested word: a full stop, a comma or another emoji takes its place. One delete removes the space, and the next one the emoji.
- **The user's own:** an emoji that the user types often comes first, in the skin tone they chose. A tap counts for the ones used most.
- **A dictated word stays,** and the emoji comes after it, until the next key. Shift and 123 count as keys, as for the suggested words.
- **If the text has changed** since the emoji was found, so that its word is no longer there, a tap changes nothing. For 0.2 seconds after a key, the keyboard goes by what it has typed itself, because iOS may still show the text from before.
- **None** where there are no suggested words. There is no switch.

`scripts/update-emoji-list.py` writes the list, `emoji-names-en.txt`, one for each language. It has the names that Unicode gives the emoji, and a list made by hand in the script for what people mean: "tick", "lol", "congrats". A wrong emoji beside every second word is worse than none. So a word that people also type without meaning a picture is left out, and one of the 1,500 most common words gets in only by hand. `EmojiNames` in `EzraFormatting` looks a name up, and `SuggestedEmoji` says what a tap does.

#### The quiet bar

Many people write another language in English letters, such as Sinhala or Hindi, and mix it with English. For them, an English guess in the middle of the bar is wrong most of the time. So the bar notices it and goes quiet. `OtherLanguage` holds the rule.

- **A stranger** is a word of two letters or more, from a to z, that is not in the list, not a name or text replacement from iOS, and wrong for iOS's spelling checker. "dont" only lacks its apostrophe and is none. Addresses, tags, numbers and "b4" are no words at all. Without an answer from the checker, a word is no stranger.
- **The bar is quiet** if there is a stranger among the last 20 finished words of this message. It is also quiet if this message has fewer than four finished words and at least three of the last 20 over all messages were strangers. So an English message after a Singlish one gets the usual bar back after four words.
- **The word being typed has no say**, because half a word is always strange. The bar changes between two words, unless the checker answers late.

| Quiet bar | Left | Middle | Right |
|---|---|---|---|
| While typing | The best guess | The word as typed | The second guess |
| After a space, or at the start | Second | The most likely word of the user's own | Third |

- After a space, only what was [learned](#what-the-keyboard-learns) helps: first what this user writes after the last word, then the words they use most. Until something was learned, the places are empty.
- No guess has the orange line, and "I", "the" and "and" do not fill empty places.
- A learned word is still a stranger here, because the question is only whether this is English.
- A text replacement stands in the middle here too, because the next space writes it.
- A name that iOS does not know, or a slip that was not repaired, also makes an English message quiet for 20 words. The guesses are then one place further to the side.

The keyboard reads the words in front of the cursor each time. Of earlier messages it keeps 20 marks in memory, stranger or not, and no words. They are gone when iOS ends the keyboard.

#### What the keyboard writes by itself

Two things happen when a space, Return or a mark such as a comma finishes a word. Both need a field that wants words and is not for a password, a code or a card, and a word that was typed on the keys. Dictated and pasted text never changes. `AutomaticChange` and `WordSuggester` hold the rules.

- **Text replacements** from the iPhone's settings are written out: "omw" becomes "On my way!". Entries that differ only in their capitals are names, and change nothing. "Omw" counts where shift came by itself, and "OMW" stays as typed. An abbreviation may consist of signs, such as "@@". It works in every language.
- **A single "i"** becomes "I", also in "i'm", "i'll", "i've" and "i'd". Only while the bar is not quiet, and only behind at least one word, if all words before it, up to 20, are known and have only the letters a to z. Not in "i.e." or "i)", and not where the user has just turned shift off or the field wants no capitals.
- **One delete** right after it takes the change back. The word stands there as it was typed, without the space, and does not change again in this place. Emptying the field ends that: the same abbreviation at its start is then written out again. After any other key, delete does what it always does. So it does behind a text in Sinhala, Hindi and other scripts with signs above or below a letter, where one delete may remove less than a whole character.

No key waits for the spelling checker. If a word before the "i" has not been judged yet, or iOS has not shown the last letter yet, nothing changes.

#### Where the words come from

The keyboard has two lists, made by `scripts/update-words.py` from English sentences of Tatoeba: 22,704 words with how common each is, and which words usually follow one or two others. They decide the order, together with what was [learned](#what-the-keyboard-learns), so a rare word does not stand in front of a common one unless this user prefers it. iOS's spelling checker (`UITextChecker`) is asked only about letters that the list does not know. Its order is no help, because it returns completions by the alphabet. Names from the contacts and the user's text replacements come from iOS too (`UILexicon`), which gives them to every keyboard. Swear words are known, so they are not called wrong, but never offered.

#### Typing never waits for the words

A key types its letter first. The lookup starts 35 milliseconds later, away from the main thread, and never twice at once. If the text has changed meanwhile, the answer is dropped and the lookup starts again. iOS wants its checker on the main thread. After an answer that took more than 4 milliseconds, the keyboard leaves it alone for twenty times as long, and the words come from the list. Meanwhile, letters that the list does not know get no quotation marks and no correction, because they may be a name. The checker is asked again when its rest is over. Its first answer does not count, because iOS then loads the dictionary. `LookupTurn` and `CheckerPace` hold these rules.

All of this works the same without Full Access, except that nothing new is learned. Terms of the [glossary](#personal-glossary) are not offered, because the keyboard never loads it.

#### What the keyboard learns

The keyboard counts which words the user writes, which follow each other, and which phrases come again and again. It keeps counts and no messages, on the iPhone only. [Section 5.8 of the architecture](../ARCHITECTURE_AND_PLAN.md#58-what-was-learned) says what is written down, and the [privacy page](PRIVACY.md) says it for the user. The user sees, changes and erases it on the page [Memory](#memory).

- **A word counts** when the next one is finished too, or when the message ends: it was sent, or the user goes to another field or closes the keyboard. It has to stand in the text then. So a word that was deleted, corrected, or changed by the app does not count, and each counts once.
- **Only what the keys and the bar have typed** counts here. Not a pasted text or a text replacement, and not a word of which a part was there before. A dictation counts too, by its own rule, once its text was inserted.
- **Never in a field** that is for a password, a code or a card, or that asks for no help with words. And never a word that is alone in its field, because it can be a password that the app shows.
- **It helps from the second use,** with at least 30 other words between the two. Then the word completes, follows the words it usually follows, and is no longer in quotation marks. Until then there is only a mark in place of the word. Two words that follow each other leave no mark, so they have to come again within 500 words. A phrase takes a few uses more, because it grows word by word.
- **A slip that came twice** can go again: one that is a letter away from a much more common word. Not if the user has taken it from the bar, also as it was typed in quotation marks.
- **A corrected spelling** is a mistake from then on, also in the bar: the right one stands in the middle. If the word list or the contacts know the old one, it is still a word, and the right one stands at the side.
- **A forgotten word** is out of use at once, and out of the files soon after, also while learning is off. So is what was forgotten in another spelling of a corrected word. What the user has added or corrected himself stays, whatever words are in it, until he forgets that. If the user takes a Forget back, the word can be learned again. The same goes for the oldest word once 1,000 later ones were forgotten, so no text says "never again". What it had counted on the keys may be gone by then.
- **An emoji** that the user has taken twice for a word comes first for that word.
- **Nothing learned is ever written by itself.** It only stands in the bar. A text replacement keeps the middle, because the next space writes it.
- **One record.** `TypedText` holds the end of what the keys have typed. "I" for "i" and the text replacements look at the same record, so the two cannot disagree. It holds the last two or three words, at most eight, and nothing after the message.
- **Typing waits for nothing.** `TypedMemory` counts away from the main thread, and `MemoryKeeper` saves after 50 words and when the keyboard goes. What was learned helps at once, before it is saved. If another keyboard has saved in between, the save starts over with its file.
- **Without Full Access** the keyboard uses what was learned before and learns nothing. The same if it cannot read what the app has said, or the files.
- **Left out:** if iOS shows an empty text for a moment although the field has some, the words that were not counted yet are dropped. The same after a dictation, a pasted text, or a cursor that was moved with the space bar.

### Listening sheet

```
+------------------------------------------------+
|  write a function that parses the date and     |
|  returns nothing when the text is empty        |
|                                                |
|                                                |
|  (X)         ||||||||||||||||||||         (✓)  |
|                0:07  Listening…                |
+------------------------------------------------+
```

- What the user has said so far stands above the buttons, with an orange waveform between them. See [Live words](#live-words). Without words, a large waveform takes their place, and the time stands above "Listening…".
- It takes the place of the whole keyboard exactly as long as a dictation runs.
- "One moment…" stands there until the microphone hears something, which takes about half a second. Then it says "Listening…", and not before: what is said earlier may be lost.
- After an update of Ezra or of iOS, the first text can take up to a minute, because iOS prepares the speech model again. The keyboard starts with that as soon as it appears. If the user dictates meanwhile, the recording starts at once, and after the check mark the sheet says "Getting ready, your text follows". If the dictation stops by itself, [another sheet](#when-a-dictation-stops-by-itself) takes its place.
- X and the check mark are in the bottom corners, where the thumbs are. X discards the recording. The check mark stops it and inserts the text.
- The light behind the waveform appears with the first audio and changes only when more arrives. It gets a little stronger with the voice.
- The time turns amber for the last 10 seconds of the 5 minutes.
- While a finger holds the microphone, "Swipe left to cancel" takes the place of "Listening…".
- The globe is there only on iPhones with a home button, at the top left, and the words begin to the right of it. Elsewhere iOS draws its own below the keyboard.

### Live words

While the user speaks, the sheet shows what the speech model has understood so far. The final text is made separately and is often better, so only that is inserted. The switch "Live words" in Customize is on at first. It costs battery, and the switch says so.

- **Grey, then solid.** The words are grey while they can still change, and the last two are softer, because the next draft changes those most often. At the tick all of them turn solid.
- **New words** come in groups, about every one or two seconds, and fade in where they stand. While the iPhone is warm they come about every 2.5 seconds and further behind the voice, so that they need not end.
- **A corrected word** with words after it that stay is orange for 0.7 seconds. If more than eight change at once, as when a finished part replaces its drafts, none is marked. Commas and capitals do not count, because the model sets them anew almost every time.
- **Lines:** six upright and four on its side, or four and three at the largest text size. The newest line is always there. When it needs room, all lines move up by one, and the top line is softer while there is more above it. If a draft is one line shorter again, the lines stay where they are. Nobody can scroll here.
- **"Say something"** stands in the place of the first word until the microphone has heard a voice, and does not come back in this dictation. After that the place stays empty until the first words, a second or two later.
- **When words end during a dictation**, because the iPhone is too slow, too hot or saving power, they fade out and the waveform grows back to its large size. Nothing is announced, because nothing is lost.
- **The text that was inserted** takes the place of the words, and leaves through the top edge while the keys come back. After X or a failure, the words fade with the sheet.
- **When the keyboard leaves the screen**, it forgets the words. If the dictation still runs when it comes back, they are there again.
- The sheet opens in the layout of the last dictation, and changes it at once if the dictation has another one in the first 0.3 seconds. After that the change is a movement.

`LiveWords`, `LineWindow`, `ListeningLayout` and `SpeechHint` in `EzraFormatting` decide all of this, and `WordsView` in the keyboard draws it.

### When a dictation stops by itself

iOS can take the microphone away while the user goes on speaking, for example for a call. The keyboard then says so with a sheet in place of the keys. Before that it goes through two steps, counted from the last loudness:

| Time without sound | What the user sees |
|---|---|
| 0.7 seconds | The bars rest, the light goes out, the time stands still and "Listening…" is gone. Most gaps end here, and nothing was said |
| 1.5 seconds | The sheet "Recording stopped", and an error haptic three times |

If sound comes back, the listening sheet does too. Quiet in the room is sound, so a pause in speaking never starts any of this, and neither does the check mark or the end after 5 minutes. A muted headset does it after about 4.5 seconds, because the app waits 3 seconds before it believes that zeros are not a quiet room. If the clock of the iPhone was set back, the loudness proves nothing for a while, and the app's silence decides after 3.5 seconds. If it was set forward during a dictation, the sheet can show for a moment, until the next sound.

```
+------------------------------------------------+
|  Recording stopped                             |
|  Your recording is saved (0:42)                |
|                                                |
|  … because his train only gets in at half      |
|  past. Can you ask your sister whether         |
|                                                |
|  (bin)     (keys)     (    Get the text  >   ) |
|  Throw away  Later                             |
+------------------------------------------------+
```

The keyboard writes such a text by itself, so most of the time the sheet only says that it is being written. "Get the text" is there if that did not work.

| What has happened | Title | Below it | Buttons |
|---|---|---|---|
| The text is being written | Recording stopped | "Your recording is saved (0:42)" | Throw away, Later, and beside them "Writing what you said…" |
| The text went in by itself | Text inserted | "Recording stopped at 0:42", and the end of the text | None. The first touch anywhere brings the keys back and types nothing |
| Nobody writes the text yet | Recording stopped | "Your recording is saved (0:42)" | Throw away, Later, **Get the text** |
| The iPhone was full | Recording stopped | "Only the first 28 seconds are saved. The last 14 seconds are missing." | As above |
| Nothing is saved | Not saved | "Recording stopped. Please say it again", and the last words that were heard | Close, Start again |
| A tap on the microphone while a recording or a text waits | Not recording yet | "Your last recording is saved", or "Your last text is still waiting" | As above, or Throw away, Later, **Insert** |
| The text came while the sheet was open, and cannot go in by itself: after Later, or in another field | Your text is ready | "From your last dictation", or that it may already be in the text | Throw away, Later, **Insert** |
| The microphone did not start after a tap | Not recording | Why, in one sentence, see [Recording](#recording) | Close, **Try again** |
| Throw away was tapped | Throw it away? | What would go, and how long it is | **Keep**, Throw away |

- **The last words stay** on the sheet, in grey: they are only what was heard so far. The start of a text that waits, and the end of one that was inserted, are solid.
- **"Your recording is saved"** is there only if all of it is in the file. If only the sound was there, it says "Your recording".
- **No tap loses anything without a second one in another place.** Keep comes to where Throw away was, so a second tap there only takes the question back. The main button never starts a new dictation, except as "Start again" or "Try again" when nothing is left to lose.
- **Touches count half a second after a change,** and not before. A finger can be on its way to the check mark in the moment in which the sheet comes. This holds for the listening sheet too when it comes back.
- **A finger that lifts late,** from the check mark's place or from the held microphone, never throws away: once the dictation has stopped by itself, X and sliding to the left do nothing.
- **Later** brings the keys back at any time, also while Ezra writes. The bar then says "Writing…", "Recording saved" or "Insert", and the text waits there: it does not come by itself any more, because the user has typed something else since. A tap on "Recording saved", or on the microphone, opens the sheet again.
- **A text that arrives while the sheet asks "Throw it away?"** does not go in, and the question does not change under the finger. After Keep it goes in, or is offered. After Throw away it is deleted too.
- **It comes by itself** when a dictation stops, and when the keyboard opens and one has stopped meanwhile, with no alarm then. After Later it stays closed.
- **No sound,** because the user may be in a meeting. VoiceOver reads the title and what is below it at once.

`StoppedSheet` in `EzraIPC` decides which case it is, which buttons it has and what a tap does, and `StoppedSheetLayout` in `EzraFormatting` where everything stands. `StoppedSheetView` in the keyboard only draws it.

### Keyboard test

A diagnostic for TestFlight, not a feature. It is off until the user turns it on in Customize, under "For testing". It answers two questions on a real iPhone: can the keyboard record by itself, and how much memory does it have?

- A tap on Test covers the keys with a panel and listens for about 1.5 seconds. The panel then shows each step in plain words: the permission, the audio session, the start of the recording, how many buffers arrived and the loudest sample. It also shows the memory before and during the recording and the highest since iOS started the keyboard, whether the app had its microphone on, the iPhone model and the iOS version.
- "Insert result" types that text at the cursor. X closes the panel, and also stops a test that is still running. So does leaving the keyboard.
- Each buffer is measured and dropped. Nothing is written, logged or sent, and the result is gone when the panel closes.
- The result is in English on every phone, because it goes back to the people who build the app.

### Messages

If a dictation cannot start or has failed, the bar above the keys says so in a few words. The message leaves after 4 seconds, with a tap, or with the next key, and it never covers the keys. VoiceOver also hears what to do next. A dictation that waits is not such a message: [its sheet](#when-a-dictation-stops-by-itself) and its line in the bar stay. `KeyboardNotice` in `EzraIPC` decides which message is shown and for how long.

## States

| State | What the user sees | Microphone |
|---|---|---|
| No Full Access | Keys | Grey. A tap says "Enable Full Access in Settings" |
| Unsigned build | Keys | Grey. A tap says "Dictation unavailable in this build" |
| No speech model | Keys | A tap says "Model not ready, open Ezra" |
| Ready | Keys | Starts recording, with a tap or while it is held |
| Preparing | Sheet without words, faint dots, "One moment…" | X cancels; the check mark waits |
| Recording | Sheet, the words so far or "Say something", live waveform, elapsed time, "Listening…" | X cancels; the check mark stops and inserts |
| Transcribing | Sheet, the words in solid colour, faint dots, "Transcribing…", progress in the check mark. "Getting ready, your text follows" while iOS prepares the model | X cancels |
| No sound for 0.7 seconds while recording | The same sheet at rest: no light, the time stands still, no "Listening…" | X cancels; the check mark stops and inserts |
| Inserted | Keys, "Undo" beside two next words | Starts recording |
| Stopped at 5 minutes | The text is inserted, and a message says why it ended | Starts recording |
| The recording stopped by itself: a call, Siri, a headset, a microphone that gives nothing, or a keyboard that iOS closed | [The sheet of a stopped dictation](#when-a-dictation-stops-by-itself), with the alarm if the user may still be speaking | Behind the sheet |
| The same, but the user tapped the check mark before the keyboard could say so | What was said until then is inserted, and a message says "Recording stopped early" | Starts recording |
| After Later | Keys, and in the bar "Writing…", "Recording saved" beside one or two words, or "Insert" beside two, for up to one day. It does not leave by itself | Opens the sheet: "Not recording yet" |
| A text that came late, more than 10 minutes after the last tap, or in another field, from a dictation that had stopped by itself or from the saved recording | "Insert", as for any text that waits, for up to one day | Opens the sheet: "Not recording yet" |
| An ordinary text that waits, for 10 minutes | Keys, "Insert" beside two words, or "Again?" if it may already be in the text. In a field without words, "Insert last" or "Insert again?" | Starts recording |
| Nothing is saved | The sheet "Not saved" with the last words | Starts again |
| No microphone | The sheet "Not recording" with the reason and "Try again" | Behind the sheet |
| Failed | The reason in a few words | Tries again |

The waveform and the light behind it move only when real audio arrives, so a dead microphone never looks alive.

Every failure names its cause: microphone permission missing, model missing, interrupted by a call in the first moment, no speech heard, or not enough memory. If the recording is saved, the sheet only says that.

## Recording

- **Tap:** starts and stops.
- **Nothing opens.** The keyboard records and writes the text itself, in whatever app the user is, and also if Ezra was closed. The microphone is on from the tap to the check mark, with the orange dot of iOS, and at no other time.
- **Without a microphone,** the sheet says why in one sentence and offers "Try again": Ezra may not use it, a call or another app has it, Lockdown Mode forbids it, or it did not start.
- **Leaving in the middle:** another app, the lock button or the Home Screen take the keyboard away. After 2 seconds the recording ends, because nobody can see any more that it runs. The text is written if iOS leaves the time for it, and otherwise when a keyboard of Ezra next appears, in any app. It then waits as "Insert", or goes in by itself if the same field is active within 10 minutes.
- **Hold:** holding the microphone for 0.35 seconds starts recording, and lifting the finger stops it and inserts the text. Sliding more than 60 points to the left first throws the recording away instead. If iOS takes the touch away, the recording goes on without the finger.
- **Length:** one dictation can last 5 minutes. Ezra then stops and transcribes what it has.
- **Cut off:** when a call, Siri or a headset takes the microphone away, Ezra does the same. It also does so when the microphone delivers nothing for 3 seconds without a notice from iOS. Nothing that was said before is thrown away. The keyboard says ["Recording stopped"](#when-a-dictation-stops-by-itself) and names no cause, because iOS does not always tell it. Only a cut in the first moment after the tap says "Interrupted, tap to try again", because there is no word in it. So does one after which no speech was found.
- **Nothing gets lost:** while you speak, the recording is also in a [protected file](PRIVACY.md) of the keyboard. It goes once its text is ready. If iOS closes the keyboard in the middle, the next one writes the text by itself.
- **A muted headset** does not end a dictation. After 3 seconds of complete silence there is no new loudness, and the keyboard says that the recording stopped. If sound comes back, the dictation goes on where it was. If the 5 minutes end it first, its text waits for up to a day like that of any other cut.
- **Fits in:** the keyboard adds the spaces a dictation needs around it, and a capital at the start of a sentence, unless the field switches capitals off. Names and code such as "iPhone" or "parseDate()" keep their form.
- **Text arrives once:** the model already works while you speak, which shortens the wait, but only the final text is inserted. The [live words](#live-words) are never inserted.
- Ezra never presses Return or Send. In a field where Return sends, searches or goes on, a dictated line break becomes a space.

## Opening Ezra when no session is active

**Switched off.** This is the older way, in which the app records for the keyboard. It is in the code, and `EzraFeatureFlags.dictatesInKeyboard` turns it on again (see the [architecture](../ARCHITECTURE_AND_PLAN.md#1-summary)). With it, the page "Customize" also has the choice how long the microphone stays ready and the live words test, "Setup" has the button that starts a session, and the microphone in the keyboard has a green dot while one runs and can only be held then.

1. The user taps the mic. The keyboard opens the Ezra app, which starts recording at once.
2. The app shows one full page: "Mic armed", how long it stays ready, and how to go back. It says so only once audio arrives. X only hides the page, and the dictation goes on. "Throw away" is a button of its own and takes two taps. Stop turns the microphone off, and what was said until then becomes a text. The page has a window of its own, so an open glossary editor cannot cover it and keeps what was typed. If the model or the permission is missing, the page says so and has the button that solves it. If the user was in Ezra already, for example at the test pad, there is no way back to show, so the page stays away.
3. The user swipes back, speaks, and taps the check mark on the keyboard's listening sheet. The app's page is gone the next time the app is opened, unless the dictation is still running.
4. The text is inserted if iOS says that the same field is still active. Otherwise the button for a waiting dictation appears. In the Simulator that is the case after every handoff.

Since iOS 26.4 an app cannot return the user automatically, so no text in Ezra may promise that.

### When Ezra is closed in the middle

This too belongs to the older way. Only one part of it is still in use: a recording from a build before 8 is shown on the home page, and the app writes its text. The keyboard has dictations of its own and does not see that one, so the card shows the text and has a button that copies it.

iOS can close Ezra at any moment, for example when a game needs the memory. What was said until then is in a file.

1. The keyboard notices within 2 seconds that no sound comes any more, raises the alarm, and shows [the sheet](#when-a-dictation-stops-by-itself) with **Get the text**. If Ezra dies later, while it writes the text, the sheet comes after 3.5 seconds at the latest, with one error haptic: nobody is speaking any more. The recording waits until the user has the text or throws it away.
2. A tap on "Get the text" asks Ezra for it. It opens the app if it does not answer, or if writing the text has failed before. **No tap on the microphone replaces the recording,** or its text once there is one: it only opens the sheet, which says what still waits. A tap never types the text by itself either, because it may belong in another chat. Only an ordinary text, which came within 3.5 seconds of the last word of a normal dictation, is replaced by a tap on the microphone.
3. The app says "Writing what you said…" and how much of it is done. If a session could start, it says that the user can go back, and shows how. Without one, it asks to keep the app open, because iOS would pause it.
4. The text goes in by itself if the same field is active, the last tap is less than 10 minutes ago and the user has not chosen Later since. Otherwise "Insert" appears.

- **Opened by its icon,** Ezra writes the text by itself, and the text then waits in the keyboard. The microphone stays off.
- **On the home page,** a card shows how much is saved ("0:42 of your dictation is saved") and why there is no text yet, with "Get the text" and "Throw away". Once the text is written, the card says that it waits in the keyboard.
- **Without a speech model,** or while iOS prepares one for minutes, the page and the card say that the recording is saved and what it waits for. Ezra goes on by itself once the model is ready.
- **If writing the text has closed Ezra before,** it does not start by itself again. The user decides on the card or in the keyboard.
- **On a full iPhone** the dictation still works, but a part of it may exist only in memory. The sheet then says how much of it is saved and how much is missing, or that nothing is saved.
- **Without the way into the app** (see the flag below), or if iOS refuses it, the sheet says "Open Ezra, and it writes the text", and has no button for that.

`EzraFeatureFlags.coldHandoffEnabled` controls this route. When it is off, the mic says "Open Ezra to arm the mic" and launches nothing, and the arrows are gone. So are the ways into the app at the top of the clipboard, and its button to the page with the switch: it then says in words where that is. The same message appears if iOS refuses to open the app. The keyboard must be complete enough to ship that way.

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

## Memory

The keyboard learns which words and phrases the user writes, from typing and from dictations. The page "Memory" shows all of it. What may be written down is in [section 5.8 of the architecture](../ARCHITECTURE_AND_PLAN.md#58-what-was-learned).

**The page**, from top to bottom:

| Part | What it does |
|---|---|
| One line | What this is, and that it never leaves this iPhone |
| Is "Carsun" right? | Speech recognition invents spellings, so a word that was only dictated is not offered. After three times the page asks about it: It is right, Fix it, or Forget. One question at a time. The app cannot see the names in the contacts, so it may ask about one that the keyboard knows |
| Sentences | How much of what the user writes is English, their words, their phrases, what comes next, and their emoji. Each entry is underlined and opens its sheet. At most 25 of them. Below, a field to teach a word or phrase |
| See all | A list in four sections, with how often each entry was used. What the user types is grey, and what the keyboard then offers is orange. The search also finds ordinary words, which the page otherwise leaves out, so the link is there as soon as any word is stored. A swipe forgets an entry, and plus adds one |
| Try it | A field with the keyboard's own bar above it: the same code and the same files, so a change shows at once. Only the names from the contacts are missing, which iOS gives to keyboards alone. Nothing is learned from this field. While the user types there, the words and the field stand together above the keyboard. In landscape the title goes for that, and there and with the largest text sizes the line that explains the field too |
| Chart | In how many of 100 cases the keyboard had offered a word before it was finished, one bar for each 1,000 words. Before there are two bars, a sentence. There is no date, because none is stored |
| Switches | Learn from me, From what I type, From what I dictate. Switching the first one off asks whether to keep or erase what is there. Kept words are not used until it is on again |
| Erase everything learned | Asks once, and says "Erased" only when the files are gone. If something is left to do, it says that, and the app tries again at each visit |
| Last lines | That all of it stays on this iPhone, what is never learned, and how to delete a password that was learned from a field that did not say what it is for |

**The sheet** of an entry has its text, "Always offer it first", how often it was typed and spoken, and Forget. If the user corrects a word that was dictated, "Write it like this in dictations" adds the correction to the [glossary](#personal-glossary). It is on at first, and does not appear for other entries. If the user corrects a word to one that is always offered first, it stays that way, also with the switch off here: only the switch on that word's own sheet takes it away. If the user gives an emoji another word, its old word goes, and so do its longer texts that begin with the old word: "thumbs up 👍" goes with "thumbs 👍".

**A change counts at once.** The app writes the file, tells the keyboard, and only then says "Saved". A message with Undo stands for 8 seconds after each change, and for 20 with VoiceOver, which also reads it out. Undo takes the glossary back too. After a Forget it promises that the word may be used and learned again, and that it is on the page. The counts of dictations are there too, unless one was counted in the meantime. Those of the keys may be gone, because a keyboard that was on the screen has dropped them. The word then says "Kept by you". An ordinary English word that has lost its counts is not kept, because it is in the word list anyway. Forget always works. It also takes away every pair and phrase with the word in it, except a name or phrase that the user has added, corrected, confirmed or once pinned, and the page says "Forgotten" and no more than that. If an entry of the glossary writes exactly this word, it goes too, whoever has made it. Otherwise the next dictation would write the word again. Then the page says "Forgotten, also in the glossary", or that the glossary still writes it if its file could not be changed. Forgetting an emoji leaves the glossary alone. Adding, correcting or keeping a word fails when the user has 1,000 entries of their own, and then the page says to forget one of those: forgetting a word that was only learned makes no room.

**When there is nothing to show**, the page says why: nothing learned yet, only ordinary words so far, the iPhone was locked, a newer version has written the files, or the user's own words are damaged. If the files are newer or damaged, nothing is used, learned or written over, and the page says what helps: an update for the one, and for both to erase everything, which asks first. Without Full Access it says that typing teaches nothing, and that a typed word that was forgotten stays in its file until everything is erased, because only the keyboard may write that file.

**It is on from the start.** The home page says so once, to everybody, with a button that opens the page. Whoever also has to read that recordings are saved reads that first.

**Sizes.** The sentences read as one text: all lines are equally far apart, a little under 40 points, and all gaps between words are a normal space. An underlined word reacts on the whole height of its line. That is less than the 44 points of other buttons, because wider lines no longer look like a text. If the word is shorter than 44 points, it also reacts a little to its left and right. A phrase stays on one line if it fits. VoiceOver reads the beginning of a sentence and then goes from entry to entry. The words above the field stop growing where those of the keyboard do.

## Undo last insertion

After a dictation or a card of the [clipboard](#clipboard), a button above the keys offers one-tap undo.

- It removes exactly the inserted characters, and only when the text before the cursor still ends with them. iOS may show the keyboard only part of a long text, so Ezra compares the part it can see.
- The text after the cursor and the field must be the same too, and nothing may be selected.
- It disappears on any key press, suggested word, edit, cursor move or new dictation, or when the keyboard closes.
- If the text cannot be checked, Undo is not offered. Undo must never delete something the user wrote.

The keyboard's own insertion also triggers the text-changed callbacks, sometimes before the new text is visible. The code ignores that first change, and checks the text again 0.2 seconds later.

## Haptics

The feedback comes when the finger lands on a key or a button, before the text changes and before anything else happens. In fast typing, the next letter is felt before the last one is in the text. `KeyboardFeedback` in `EzraIPC` decides what each event feels like, and `KeyLanding` in `EzraFormatting` keeps the order.

**Whatever Apple's keyboard also has feels as it does there.** Its keys do not use UIKit's impacts. Each plays one short tap of Core Haptics, with an intensity and a sharpness from 0 to 1. Which touch gets which tap was read from UIKit of iOS 27. The numbers are those of iOS's own pattern files, as the authors of the open-source keyboard [iikb](https://github.com/AVGVSTVS96/iikb) read them from an iPhone with iOS 27. Apple also varies each tap by up to 5% at random, which nobody feels, and Ezra leaves that out. Whether the two keyboards feel the same is still to be compared on an iPhone.

| Event | Feedback | When |
|---|---|---|
| Letter, number or symbol, an emoji, the symbol of a group of emoji, a suggested word | Apple's tap for text: 0.51, sharpness 0.31 | Finger lands. None for a slide from 123 or shift: the finger has felt that key. None for a finger that scrolls the emoji |
| Space | Apple's tap for space: 0.43, sharpness 0.64 | Finger lands |
| Shift, 123, the emoji key, ABC, return, globe, the search field and its cross, the clipboard button, and a small button without a feel of its own | Apple's tap for other keys: 0.49, sharpness 0.229 | Finger lands. None for a grey Return, or for shift that turns itself on |
| Delete | Apple's tap for delete: 0.45, sharpness 0.313 | Finger lands |
| Each repeat of a held delete that removes a character | Apple's lighter one: 0.35, sharpness 0.313 | Before the text goes. None once the field is empty |
| Each repeat that removes a whole word, or a swipe to the left on delete | Apple's for fast deleting: 0.40, sharpness 0.313 | Before the text goes |
| The held space bar becomes a trackpad | Medium impact at 80% | At that moment. Apple's keyboard plays the feel of a link that opens its preview, which has no public name, so this is the nearest **(unproven)** |
| A held key, emoji or card opens its bar, and the finger is on another item of it or slides to the symbol of another group | Selection, as on Apple's keyboard | As it opens, and with each item. None beside the bar |
| The held microphone records, or lifting the finger now cancels | Rigid impact | At that moment |
| Microphone | Heavy impact | Finger lands |
| Check mark, or lifting the finger that held the microphone | Rigid impact | Finger lands, or lifts |
| X, or lifting the finger to cancel | Soft impact | Finger lands, or lifts |
| Undo | Soft impact at 70% | Finger lands |
| Text inserted | Success | The text is there |
| A card of the clipboard inserted, or a picture ready to paste | Medium impact at 100% | The text is there, or the picture is on iOS's clipboard. None for a finger that scrolls |
| All copies deleted, but for the pinned ones | Rigid impact at 80% | They are gone. A copy that joins by itself is not felt |
| The recording stopped by itself while the user may still be speaking | Error, three times, 0.7 seconds apart | After 1.5 seconds without sound. A finger that lands anywhere on the keyboard ends it |
| Failed, Ezra was closed after the check mark, or a tap on the microphone while a dictation still waits | Error | The failure is known, or the sheet opens. None for a dictation that has stopped before the keyboard opened |

- Moving the cursor with the space bar, choosing an item of a bar and letting go beside it have no feel, because they have none on Apple's keyboard. So pinning or deleting a card is not felt either: the finger felt the item, and the cards show the rest. A failure is.
- Standard is exactly Apple's strength. Subtle is 70% of it and Crisp 140%, with the same sharpness. They change the taps of the keys and nothing else.
- A finger that slides from one letter to the next feels only the first.
- A microphone that cannot dictate feels like a small button, and then like a failure.
- Three errors in a row are the only feel that repeats without a finger. The user is speaking and does not look at the phone, and one buzz is easily taken for a message. There is no sound. While the alarm runs, a text that goes in is not felt.
- The taps of the keys come from an engine that belongs to the keyboard (`KeyTaps`), as on Apple's keyboard. It starts when the keyboard appears and stops when it goes. iOS may let it sleep while nobody types. If iOS has stopped it, the next key starts it again and is felt a moment later. If iOS refuses it twice in a row, the keys do without for ten seconds, or until the keyboard appears again, so that typing is never slower for it. UIKit's generators share one engine, and iikb found that it can stay asleep after the keyboard has moved from one app to another.
- UIKit's generators, for everything else, are made once and belong to the keyboard's root view. iOS lets them go idle within seconds. So the likely ones are prepared when the keyboard appears, and after each event the ones that may come next.
- The app calls `setAllowHapticsAndSystemSoundsDuringRecording(true)`, because iOS mutes haptics during recording by default. Apple documents this for the recording app. M0.5 tests whether it also covers the keyboard, which is a separate process.
- Sources disagree on whether keyboard haptics need Full Access. M0.5 tests both.
- A setting turns all haptics off, and another sets the strength of the keys. No state may depend on haptics alone.

### Key clicks

Each key and button also plays the click of iOS when the finger lands, and so does each repeat of a held delete. Ezra has no sound and no switch of its own for this: iOS plays the click only if the user has Sound on in Settings, under Sounds & Haptics, Keyboard Feedback. Turning haptics off in Ezra does not turn the clicks off.

[Apple's guide](https://developer.apple.com/library/archive/documentation/General/Conceptual/ExtensibilityPG/CustomKeyboard.html) lists clicks among the things that a keyboard gets with Full Access. Whether they are heard without it, and while the app records, has not been tested on an iPhone.

## Session and Live Activity

Switched off, like [opening Ezra](#opening-ezra-when-no-session-is-active).

- The user can choose Off, 1 (default), 3, 5 or 15 minutes, or 1 hour. The time counts from the last use, and each dictation restarts it. With Off, the microphone stops after each dictation.
- A session always ends 60 minutes after it started. If a dictation is running at that moment, it finishes first.
- A session starts with a dictation, when "Get the text" opens the app, or with Start session on the app's Setup page, which Customize leads to. That page counts down to the end of the session and has an End button.
- The Live Activity shows the remaining time and a Stop button. Stop turns off the microphone at once. If a recording is running, what was said so far is still transcribed and inserted.
- During a dictation the Live Activity counts up and says "Listening". It never shows what was said.
- If the user has disabled Live Activities, the session still works, and the app and keyboard show its state. Customize says that the Lock Screen does not show the session.
- If the user swipes the Live Activity away, the session goes on and the activity stays away until the next session.
- A phone call, Siri or a change of the microphone, such as a headset being connected, ends the session. A dictation that is running keeps what was said, see [Recording](#recording). iOS may not let the app restart the microphone from the background, so the next dictation opens Ezra again. For a call that shows only as a banner, Ezra asks iOS to leave the microphone alone until the user accepts it. Apple's header says that iOS silences system audio then, and Ezra asks for the whole session, so the iPhone may not ring for such a call until the session ends **(unproven)**.
- Music in other apps goes on during a session.

## Live words test

Hidden while the keyboard dictates by itself, because it measures the app.

A diagnostic for TestFlight, not a feature. It is in Customize, under "For testing", and answers one question on a real iPhone: is the speech model fast enough for [live words](#live-words), and what do they cost?

- With live words on, the speech model also works on what was said so far, again and again, while the user dictates. Each time is a draft. The text that is inserted stays the same, and it always comes first: a draft stops when a part of the dictation is ready for the model, and at the tick.
- Drafts use more battery. They run only while a dictation records, less often on a warm iPhone, and not in Low Power Mode or on one that is critically hot.
- If the iPhone turns out to be too slow for drafts, there are no more until Ezra starts again or another speech model is chosen. The page then says "No more drafts with this model" and why.
- The page lists the last ten dictations, with live words and without them, so that the two can be compared. A dictation that was cancelled with X is not listed.
- For each dictation it shows how long it was, how many drafts ran and failed, how long they took, how far behind the voice their words were, how long a running draft took to stop, how long the text took after the tick, heat and memory.
- "Copy result" copies the list as text. It is in English on every phone, like the keyboard test, and it never holds a word that was said.
- The list is kept in memory only. It is gone when the app closes.
- It also shows how close iOS was to ending the app: the highest processor use over 60 seconds, and the longest gap between two pieces of sound. iOS ended another app after 48 seconds of work within 60, which is 80 %.
- These numbers of the last dictation are written to a small file once a second. If iOS ends the app in the middle, the page shows them under "Before the app was opened", with how long the recording was by then and what the app was doing.

## Onboarding

The first launch is a short walk with one thing per page. `SetupFlow` in `EzraSetup` decides which page comes next, and `PageWriter` in the app writes what it says.

| Page | What the user does | What ticks it off |
|---|---|---|
| Welcome | Taps Get started | Nothing to tick |
| Speech model | Taps Download. The page goes on by itself, and the download shows at the top from then on | The model is where the keyboard can use it |
| Microphone | Taps Continue and answers iOS | iOS says that the app may record |
| Keyboard | Taps Open Settings and turns on two switches. A moving picture shows which | iOS lists the keyboard among the active ones |
| Try it | Chooses Ezra with the globe key, taps the orange microphone and speaks | Full Access: the keyboard's marker. First words: a text arrived in the field in one piece |
| All set | Nothing. The home page opens by itself | |

**Rules**

- A tick is never remembered. Each time the app comes to the screen it asks iOS again, and the ticks on the home page follow.
- Only the page is saved, so the flow goes on where the user left it. This matters even without leaving on purpose: iOS ends the app when Full Access or the microphone changes in Settings.
- A step that is done already is left out. Back shows it anyway, and then nothing moves by itself.
- Whoever used Ezra before it had an introduction does not see it by itself. The sign is a marker from the keyboard and an answered question for the microphone.
- "Show the introduction" in Customize goes through every page again, also the ones that are done, and each of them waits for Next. It ends on the home page too. It is not saved, and a link from the keyboard ends it early.
- After a tick the page goes on by itself. With VoiceOver or Switch Control it waits for Next.
- Every step can be left for later, except the first download and the question for the microphone, which take one tap. Try it offers "Do this later" until the user speaks. The last page then says what is missing, and the home page has the button for it.
- The microphone page says Continue and not Allow, because the next thing on screen is iOS's own question.

**Settings.** One button opens the app's own page in Settings with `UIApplication.openSettingsURLString`. From there it is Keyboards, the switch for Ezra, Allow Full Access, and Allow. This is the same on iOS 18, 26 and 27, and `SettingsGuide` holds it in one place for each iOS version. The app has an empty `Settings.bundle`, because without one this page may not exist before the first permission. iOS sometimes opens the first page of Settings instead, as the iOS 27.3 Simulator does, so the page also says: Apps, then Ezra. Where an iPhone lands is **(unproven)**.

**What the app knows about its keyboard**

- *Added:* iOS puts the identifiers of the active keyboards among the defaults of every app, as `AppleKeyboards`. The key is not documented. If it is missing, the marker decides.
- *Full Access:* iOS has no answer for the app. The keyboard writes a marker each time it opens, and only a keyboard with Full Access can. If the keyboard is on screen in the app's own field for four seconds without a new marker, Full Access is off.
- If Full Access is turned off later, the tick stays until the keyboard opens in the app the next time. The keyboard itself says at once what is missing, and the setup page shows when the app last heard from it.

**The model**

- The download goes on while the user does the other steps, and after they leave the app. If iOS ended the app meanwhile, it goes on at the next start.
- Without internet, iOS waits and reports nothing. After 15 seconds without progress the app says that it waits.
- With too little storage the page says how much to free, and offers Later.
- The app only puts the model where the keyboard finds it, which takes a moment. The keyboard prepares it when it first appears. Only English models are offered, because the keyboard's engine knows no other language.

With VoiceOver, each page starts at its title, and a change is announced. With Reduce Motion, larger accessibility sizes or in landscape, a numbered list replaces the moving picture, and pictures without information go.

## Look

**Sizes.** Every key has the place and the size that Apple's keyboard gives it, and so does what stands on it. They were measured on an iPhone 12 Pro Max with iOS 27.3. Upright, a letter is 36 by 45 points with corners of 8.5, and the rows are 56 points apart. Small letters have 25 points, and capitals, digits and signs 22. On iPhones narrower than 414 points the rows are 54 points apart. With the phone on its side, the [split keys](#split-keys) keep places of their own, and only the letters, symbols and corners follow Apple's.

**Two surfaces.** The user chooses with "Graphite keys" under Customize. It is off at first.

- **Flat** is how Apple's keyboard looks. All keys have one colour, without light, line or shadow, and the ground is iOS's own grey. Shift differs only by its symbol. While the space bar is a trackpad, keys and letters nearly go.
- **Graphite** has a deeper ground, and keys that catch light. The keyboard keeps the choice in its own storage too, so that the first keys already have it.

The rest is the same in both. The keyboard has one grey surface. It lies over the grey that iOS draws around every keyboard. That grey is glass, so the surface covers it wherever words, keys or emoji stand, and nothing of the app in front shines through there. At the edges it has iOS's own grey and ends at nothing, so no second tone shows between the two. The light set works the same way.

- **Graphite keys** catch light on their top edge: a gradient, a thin bright line along the top, a hard line below and one soft shadow. Function keys are darker than letters. A pressed key is lighter, and a key that was let go stays a little brighter for a fifth of a second.
- **Orange** is only where something is active: the microphone, the check mark, the waveform, Return where it finishes something, the space bar while it is a trackpad, the highlighted item above a held key, the caret in the search field, a card that was tapped and its number, the line below the cards where a tap does something, the arrow of Undo, the main button of the sheet of a stopped dictation, the bars there while Ezra writes, the symbol of "Recording saved", the line under a correction, the button for a waiting text, "Transcribing…" with its spinner, for a moment a corrected word among the live words, and "Insert result" in the keyboard test. Graphite keys for shift and caps lock turn light instead, and differ by their symbol.
- **Buttons** and suggested words in the bar have no background until a finger lands on them. Messages and offers have one.
- **The bar above a held key** is lighter than the keys, with the same bright line on its top edge. Everything behind it is at half strength.
- **Phone on its side:** iOS's grey is also on the left and the right, so the surface ends at nothing there too. From 14 points inside the edges it covers everything: both halves of the keys, the gap between them and the words. Behind graphite keys the grey is even, and gets lighter only towards the edges: over 118 points on the left and the right, behind the words at the top, and over 54 points at the bottom. The bar above a held key stays 20 points away from the left and right edges, so that its shadow is not cut off. While the microphone listens there are no keys, and the deeper grey would be a cloud around the waveform. So iOS's grey is everywhere then, and it still covers the app.
- **Light and dark:** the keyboard has no choice of its own. iOS draws its grey light or dark, as the app in front wants it, and the keyboard always has the same set of colours. A dark keyboard on iOS's light grey was a black slab in a light frame, which is how build 5 looked in Messages on a phone in light mode.

### Motion

| What | How | With Reduce Motion |
|---|---|---|
| Button under a finger | 92% of its size, and back with a small bounce in 0.22 seconds | Only the colour changes |
| Letter above a finger | Grows out of the key in 0.13 seconds. Gone at once when the finger lifts | There at once |
| Graphite key let go | A light on it fades within 0.2 seconds | None |
| Trackpad starts | A ring leaves the finger | None |
| A held key opens its bar | A ring leaves the key. The bar opens from the finger's side in 0.24 seconds, and everything behind it fades to half its strength | No ring. The whole bar fades in within 0.1 seconds |
| The finger moves to another item | The highlight glides there with a small bounce | It is there at once |
| The bar closes | Fades out in 0.13 seconds | A fade of 0.1 seconds |
| The emoji open | The keys step back while the emoji come up from 12 points below, within 0.26 seconds | A fade of 0.1 seconds |
| ABC | The same way back | A fade of 0.1 seconds |
| The keyboard gets higher for the emoji, and lower again | Its top edge moves within 0.26 seconds. The keys stay where they are | The same within 0.1 seconds |
| The search among the emoji opens and closes | The letters or the groups come up from 12 points below within 0.26 seconds, and what was there steps back. The row of emoji fades in within 0.17 seconds. The field moves with the top of the keyboard | A fade of 0.1 seconds |
| The caret in the search field | iOS's own. Without Full Access, a drawn one that blinks and is there while somebody types | iOS decides. The drawn one is always there |
| The clipboard opens and closes | The same as the emoji | A fade of 0.1 seconds |
| Card under a finger | Lighter at once, and back within 0.2 seconds | Back within 0.1 seconds |
| A tapped card gets its number | It grows with a small bounce in 0.28 seconds | It is there at once |
| The picture of a card | It fades in within 0.17 seconds, once it is read | A fade of 0.1 seconds |
| A new card | It slides in from 40 points to the left, and the others glide to their places | It is there at once |
| A deleted card | It shrinks to 85% and fades, and the others close the gap | It is gone at once |
| A copy joins by itself with the clipboard closed | The filled symbol of the button fades in within 0.17 seconds, and after a second the other one | A fade of 0.1 seconds |
| Emoji under a finger | 116% of its size at once, and back with a small bounce in 0.3 seconds | Only a light behind it |
| Another group of emoji | The grey circle glides to its symbol with a small bounce. The emoji are there at once | The mark is there at once |
| Dictation starts | The keys step back while the sheet comes up from 12 points below, and the microphone turns into the check mark, within 0.35 seconds | A fade of 0.1 seconds |
| Dictation ends | The same way back | A fade of 0.1 seconds |
| A dictation stops by itself | X becomes the bin, the check mark grows into the main button and the clock moves up to the length of the recording, within 0.38 seconds. The title comes from 6 points below | A fade of 0.1 seconds |
| Another case of that sheet | The buttons move to their new places with a small bounce in 0.34 seconds, and texts fade in 0.2 seconds | A fade of 0.1 seconds |
| Ezra writes the text of a stopped dictation | The bars turn orange one after the other, and again every 2.4 seconds | About half of them stay orange |
| New suggested words | Fade in within 0.17 seconds. The places stay | A fade of 0.1 seconds |
| New words, and the tick | A fade of 0.2 seconds | A fade of 0.1 seconds |
| The words need one more line | All lines move up by one in 0.26 seconds | The same fade, without movement |
| A word is corrected | Orange, and grey again within 0.7 seconds | The same, with a shorter fade |
| The inserted text leaves the sheet | Up by 70 points in 0.21 seconds, while it fades | A fade of 0.1 seconds |
| Words begin or end during a dictation | The waveform changes its place and size in 0.25 seconds | A fade of 0.1 seconds |
| Undo, a message, what the "…" of the clipboard opens | Fade in from 3 points below in 0.17 seconds | A fade of 0.1 seconds |

`Motion` in the keyboard holds the durations and springs. No animation delays a key or a tap.

## Colours

`Design/Palette.swift` holds every colour once, and the app, the keyboard and the Live Activity compile it. The dark set was designed first: near-black pages, charcoal cards, and one warm orange accent. The app is dark unless the user chooses Light, or System to follow the phone. The keyboard has the colours of the app it is used in. The Live Activity is always dark.

- The accent marks the one main action, the running microphone and what is chosen. Green means ready, amber needs attention, and red is only for errors, deleting and the Stop button of the Live Activity.
- The accent is never decoration. [Look](#look) lists where the keyboard uses it.
- Text on the accent is dark in the dark set and white in the light set, so that it stays readable.

## Accessibility

- Every control has a VoiceOver label, and a hint where the label does not say what will happen. State changes are announced.
- Punctuation keys are spoken by name. Caps lock is also an action on Shift, because two quick taps are not possible with VoiceOver.
- VoiceOver users start and stop with a double tap. Hold is never the only way.
- [Split keys](#split-keys) are read row by row, across the gap. The two G keys, V keys and space bars have the same name, because they do the same.
- A grey Return is dimmed for VoiceOver.
- The digits of the pad are spoken without the letters below them. The endings of web addresses are actions on ".com", and on the "." of an e-mail field. Where a quote is typed curly, the straight one is an action too.
- Accents, the other signs of a number or symbol, and the symbols of 123 are actions on their keys, in VoiceOver and in Switch Control, so nobody has to hold a key. If someone does, each item under the finger is announced. A bar that stays open is a row of keys with a Close button, and the escape gesture closes it.
- VoiceOver reads each emoji by the name that iOS has for it. The skin tones are actions on the emoji, the names of the groups are headings that only VoiceOver has, and it also says the name after its gesture for scrolling. The symbols are buttons with the name of their group, the one on screen is selected, and the escape gesture leads back to the keys.
- The search field says what it is and what is in it. With Full Access, VoiceOver can also move its cursor and select in it, as in every text field. Once typing pauses for a second, VoiceOver says how many emoji were found. The escape gesture leads from the search to all emoji.
- A picture among the cards says "Photo" and how old it is, and after a tap what is left to do. A card of the clipboard reads its text, how old it is or that it is pinned, whether it is a link, and its number after a tap. Pin, Unpin and Delete are actions on the card, and VoiceOver says when one is done or why it did not work. A copy that joins by itself is announced as "Added to the clipboard", without its text and without interrupting. The title says how many copies there are, and the escape gesture leads back to the keys. The keyboard never reads out a copy by itself.
- Each suggested word is a button that says its word and what a tap does. A phrase is read in full, also if the bar shortens it. An emoji beside them says its name, that it is a suggestion, and what a tap does. New words are not announced, because they change with every key.
- Text follows the chosen text size. A suggested word grows to 19 points, then gets smaller to fit its place, and ends in "…" if it is still too long. A phrase has the "…" in the middle. In the keyboard it stops growing where it would no longer fit (letters at 30 points, function keys at 22), and keys never move or shrink. The full message goes to VoiceOver.
- In the app, rows become columns and screens scroll at the largest sizes. In the introduction the buttons then scroll with the text.
- Reduce Motion replaces the waveform with a level bar, holds the light behind it still, and stops the ring, the arc and the arrows on the handoff page, and everything that moves in the introduction. [Motion](#motion) lists the rest of the keyboard.
- Every control in the keyboard's bar, the search field and its cross, and every control on the listening sheet and on the sheet of a stopped dictation reacts on at least 44 by 44 points, upright and on its side. An emoji has at least 53 by 52 points in the panel and 51 by 44 in a search. The symbols of the groups are narrower on an upright iPhone, as [Emoji](#emoji) says.
- Recording is shown by shape and text as well as colour.
- Live words are one element for VoiceOver, and it reads them when the user goes there. VoiceOver never reads them by itself: the phone would hear its own voice and write that down too. The focus starts on the check mark, and the text is announced once it is inserted.
- When a dictation stops by itself, VoiceOver says so at once and in full, also how long the recording is, and the focus goes to the title of the sheet. The last words are read when the user goes there. The escape gesture means Later, or Keep while the sheet asks.
- The words have a contrast of at least 4.4 to 1 in both sets of colours, and the last two and the top line about 3 to 1. This was computed from the greys of a real iPhone's keyboard, with the light behind the words at its strongest. The final text is never that soft.

## Keyboard memory rules

The budget is under 30 MB in steady use and under 45 MB at peak. iOS does not publish its limit; reports range from about 30 to 90 MB. An iPhone 12 Pro Max allowed about 77 MB, and the keyboard used 19 MB while typing and 50 MB at most, after a scroll through every emoji ([Debug build](device-runs/2026-12-24-keyboard-memory.md)). A [Release build of build 7](device-runs/2026-12-25-build-7.md) used 18 to 23 MB in steady use and 61 MB at most while all emoji were scrolled, with larger emoji. That peak is over the budget, and iOS still left 38 MB.

**During a dictation** the budget is under 60 MB, and under 70 for a moment. On an iPhone 12 Pro Max it was [44 to 52 MB](device-runs/2026-12-25-whisper-in-the-keyboard.md), and 66 for a moment right after the emoji.

1. UIKit only, and no SwiftUI. WebKit and Core ML are there for a dictation alone. The page of the microphone and the speech model go when the keyboard leaves the screen, when the emoji open and when iOS warns, but not in the middle of a dictation. The model also goes 20 seconds after its last use. In a dictation, that is a pause of 20 seconds. With live words it is back half a second later, and otherwise with the next piece of speech. AVFAudio is there for the [keyboard test](#keyboard-test) alone, in one file. The keyboard links it even while the test is off, and what that costs has not been measured on an iPhone.
2. Only the view in front exists. The key grid is released once the emoji, the clipboard or a sheet of the dictation has replaced it, and drawn again when they leave.
3. QWERTY is one view that draws its keys and finds touches itself, not a view per key. A key press draws only that key and the edges of its neighbours again. The keys of a row share one shadow. One for each key would take longer, and one for all rows would need a buffer as large as the keyboard.
4. No blur, no offscreen rendering and no stacked full-size images. One full-keyboard image costs about 4 MB at 3x scale. The upright surface, the round buttons and the letter above the finger are gradient layers, which need none. With the phone on its side, a gradient layer cannot end at nothing on all four edges, and a mask would need a buffer as large as the keyboard. So the surface is then one small picture, of which iOS stretches only the pixels in the middle. A shadow on a layer always has a path, and nothing is masked. The live words are one picture, only of the lines that can be seen and one more.
5. The waveform is one shape layer fed from a small fixed buffer. It is redrawn for each frame only while the bars move to a new level.
6. A recording goes to the disk piece by piece, and only what the model has not written yet is in memory. The glossary is read for a dictation and let go after it. The clipboard history is the keyboard's, and is in memory only while its panel is open, and for the moment in which a new copy is compared with the others and saved. A photo is never decoded as a whole: iOS writes it into a file, and JPEG and HEIC can be opened at a small size. Any other picture has to be decoded once for its card, so it may have at most 4 million pixels, and a GIF 2 million. After that only the small pictures of the cards on the screen are in memory, and each goes with its card.
7. No images where an SF Symbol works, and no custom fonts.
8. The process is reused, so leaks add up. The memory test shows and hides the keyboard 50 times.
9. Emoji are drawn in one size, at two pixels for each point, and only when they come on screen. The panel, its cells and their pictures go when it closes. But iOS keeps something of every emoji that a process has drawn, and offers no way to release it. On a Mac, all 1,923 emoji left about 16 MB that count against the limit, so about 8 KB each, and larger pictures that the system took back by itself. At today's size (38 points, before that 28) it was the same 16 MB. Drawing at three pixels took more than one and a half times as long, and needs more than twice the memory for each picture. So the cost grows with the number of different emoji that were on screen, and has an end. On an iPhone 12 Pro Max it was about 29 MB, and a second scroll added nothing ([measured](device-runs/2026-12-24-keyboard-memory.md) in a Debug build, with the smaller emoji of build 6). With today's size and a Release build, the highest was 61 MB, and a second scroll added nothing to it. The [release checklist](RELEASE_CHECKLIST.md) says how to measure it in a Release build.

| Feature | Cost in the keyboard |
|---|---|
| Surface | One gradient layer. Once the phone was on its side, one picture of about 90 KB, and a second one for graphite keys |
| Top bar | Two buttons, plus the last inserted text |
| Suggested words | Five labels and two lines, of which two labels are for emoji. The three lists, 570 KB together, are mapped from their files, so iOS loads only the pages that a search touches and can drop them again. At most 4,000 names and replacements from iOS. What iOS's spelling checker needs has not been measured on an iPhone |
| What was learned | The counts in tables, and those of the last 50 words until they are saved. With every file full, 1.4 MB stay, or 1.5 MB in Sinhala letters, which take three bytes each. Reading them makes a new process grow by more: 2.7 MB, or 3.1 MB in Sinhala letters. That is 0.1 MB above the limit of 3 MB that the plan has for reading. It takes 6 to 15 ms with the look for forgotten words, of 20 ms (all of it measured on a Mac, none on an iPhone). After 10,000 words, the people in the simulation had about 800 of at most 3,000 words |
| Listening sheet | A few labels, two buttons and one gradient layer for the light, in place of the keys |
| Sheet of a stopped dictation | Seven labels, three buttons and 40 small layers for the bars, in place of the keys and the listening sheet. At most 400 characters of a text that waits. Gone with the sheet |
| Waveform | One layer and 32 numbers |
| Live words | One picture of 2.8 MB upright and at most 4.5 MB on its side, computed for an iPhone 12 Pro Max, and a second one during a fade. TextKit for the text. Drawn again only when a draft differs, and gone with the sheet |
| QWERTY | One view, and one small view for the letter above the finger. It goes when iOS warns about memory |
| Bar above a held key | One view, empty and hidden. One label for each item, at most eight, only while it is open |
| Emoji | Only while they are open, in place of the keys: the list as text (16 KB in the binary), one cell and one picture of 32 KB for each emoji on screen and for the few cells that wait to be used again, nine symbols and two keys. An upright page of 32 takes 1.0 MB, and one of 39 to 42 on its side 1.3 MB. No other pictures are kept. What iOS keeps afterwards is in rule 9 |
| Search among the emoji | In place of the groups, with the keys below it: one text field with at most 60 characters, and one row of emoji, of which only those on screen are drawn. The field is made with the emoji and goes with them. What iOS loads when it first gets the focus has not been measured on an iPhone. The words, 92 KB, are mapped from their file like the word lists, and only while the search is open |
| Clipboard | Only while it is open, in place of the keys: the texts, at most 70 with 30,000 bytes each, so 2.1 MB, one cell with three labels for each card on screen, and three keys. A card shows no more than the first 200 characters. A picture on a card has at most 400 by 400 pixels, so 0.64 MB, for about nine cards at once. A tap on one takes up to 5 MB for a moment, and as much again if iOS copies it. On an iPhone, a photo of 4.2 MB took the keyboard from 22 to 27 MB. Closed, it keeps the time of the next copy that is due and the last facts from iOS. The look each second asks iOS for two numbers. On a Mac it took about 0.03 milliseconds of the main thread |
| Motion | A plain layer for each key that was let go, for 0.2 seconds |
| Haptics and key clicks | One Core Haptics engine with a player for each of the six taps, only while haptics are on, and six system generators, made once. On an iPhone, a fresh keyboard with it used 18 to 19 MB. iOS plays the click |
| Keyboard test | AVFAudio is linked. The rest exists only while the panel is open, in place of the keys |
| Glossary, commands, filler words | Only while a text is formatted |
| Microphone | One web view with one page of text, made 0.6 seconds after the keyboard appears. WebKit's own processes do not count. With the model loaded, a whole dictation used 48 to 52 MB, against 44 to 45 without the microphone |
| Speech model | About 25 to 30 MB while it is loaded, the same after nine texts. The weights belong to the Neural Engine and do not count. The first preparation needs at most 36 MB |
