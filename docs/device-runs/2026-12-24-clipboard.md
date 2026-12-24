# The clipboard in the keyboard, 24 December 2026

## Setup

- A test build with the clipboard as in this pull request, and with the branches that follow it. Debug build, driven by `ClipboardUITests` over the cable, with made-up words
- iPhone 12 Pro Max (`iPhone13,4`), iOS 27.3.1, in light mode, Full Access on, Paste from Other Apps as it was
- The clipboard history was switched on for the test only. Afterwards it was off again and its copies erased

## Steps

1. Copied a word in Ezra's test field, opened the clipboard, tapped the card twice, closed the clipboard, took the second one back with Undo, and typed on.
2. Copied another word while the clipboard was open, and tapped what the keyboard offered.
3. Held a card and slid to Pin, then erased the others with Delete all.
4. Turned the iPhone on its side and back with the clipboard open, and tapped a card there.
5. Copied a word in the search field of Settings, opened the clipboard there, tapped Allow Paste 4 seconds later, and tapped the card.

## Result

| Step | Result |
|---|---|
| 1. A tap types a card, the clipboard stays, the card gets its number, Undo takes only the last one back | Pass |
| 2. The keyboard sees a new copy by itself and offers it, and one tap adds it | Pass |
| 3. The pinned card moves to the front and survives Delete all | Pass |
| 4. The cards follow the turn, no button gets too small, and a tap types | Pass |
| 5. iOS asks, the clipboard stays behind the question, and the copy comes after the answer | Pass |

## Surprises

- The same copy has another number in the app than in the keyboard. That was found on this iPhone, and [has its own page](2026-12-24-clipboard-counts.md).

Not tried: Paste from Other Apps set to Allow, so copies that join by themselves; what password apps copy; a list in place of cards; the feel of the hold, because a test has no finger; more than a few copies.
