# What iOS asks when the keyboard looks at the clipboard, 24 December 2026

## Setup

- A test build with a small probe in the keyboard, which is in no pull request. Debug build, driven by UI tests over the cable, with made-up words
- iPhone 12 Pro Max (`iPhone13,4`), iOS 27.3.1, Full Access on. No setting was changed

## Steps

1. Opened Ezra's test field, asked for the facts of the clipboard, then copied a word in that field while the keyboard stayed open and watched the count.
2. Read the copy, twice.
3. Opened the search field of Settings, copied a word there, read it with the keyboard, tapped Allow Paste, and read it again.

## Result

| Question | Answer |
|---|---|
| Does the count rise in a keyboard that stays open? | Yes, by one, seen at the next look |
| What do the count, the number of items, the type names and "has text" cost? | 1 to 3 ms, and iOS asks nothing |
| A copy made in Ezra's own app | Read without a question, 24 and 29 ms |
| A copy made in another app | iOS asks: "Ezra" would like to paste from "Settings", with Don't Allow Paste and Allow Paste |
| Does the keyboard stay while iOS asks? | Yes, and its keys work afterwards |
| How long does the read take then? | Until the answer: 2.5 s here |
| The same copy, read again after Allow Paste | No question, 25 ms |

## Surprises

None: this is what sections 5.5 and 5.7 of the architecture document count on.

Not tried: what changes with Paste from Other Apps set to Allow, where that row is in Settings, pictures, and what password apps copy.
