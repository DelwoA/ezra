# Keys that look and type like Apple's, 25 December 2026

## Setup

- iPhone 12 Pro Max (`iPhone13,4`), iOS 27.3.1, on the cable, dark mode, Full Access on
- Debug builds of `feat/key-look`, which holds the typing habits and the emoji search too. The first runs were at `03f7571` without the signs, the others at `62a6423`
- The screen tests of the repository, one finger, only in Ezra's own test field and in the search field of Settings, with made-up letters
- For Apple's keyboard: a text field of the test helper and the search field of Settings. Pictures of both keyboards at the same places of the screen

## Steps

1. Took pictures of Apple's keyboard: letters, capitals, numbers, symbols, a held letter, the space bar as a trackpad, all kinds of Return, dark and light, upright and on its side.
2. Took the same pictures of Ezra's keyboard and laid them beside each other. Measured keys and signs in the pixels.
3. Ran the screen tests.

## Result

| What | Apple's | Ezra's |
|---|---|---|
| First row of keys, upright, below the top of the screen | 631 points | 631 (632.5 before the last change) |
| A letter key, from key to key | 36 x 45, 42 x 56 | the same |
| Shift and delete, 123, emoji, space, Return | 48.7, 46.3, 46.7, 204.7, 99.3 wide | the same, to half a point |
| The letter above the finger: Q, P, M | 60 points wide | the same place and width. Above the first row it is lower than Apple's, because a keyboard from the App Store cannot draw above itself |
| Digits and signs | 34 signs measured | the same height above the line, to about half a point; `%`, `~` and `€` have slightly other shapes |

| Screen tests | Result |
|---|---|
| Typing: capitals and shift, slides from 123 and shift, the space bar as a trackpad, a swipe on delete, the test field on its side | 5 of 5 passed |
| Typing: Return is grey while a search field is empty | failed first, see below. Passed after the fix |
| Held letters and 123, accents, a Row that stays open | 3 of 3 passed |
| Keys in two halves | 4 of 4 passed |
| Emoji: typing, search, holding in the search, turning the phone, groups | 6 of 6 passed |
| Emoji: the ways out of the search | failed first: the cross grew when it was tapped, and reached out of the keyboard. Passed after the fix |
| Suggested words | 3 of 3 passed |
| The switch for graphite keys | passed |

## Surprises

- Everything on Apple's keys stands about 1.7 points lower on this iPhone than in the Simulator with iOS 27.2. The iPhone counts.
- In a search field of Settings, `hasText` still said yes after the last character was deleted, and iOS reported nothing more. Return stayed active. The Simulator does not show this.

## Not shown

Two fingers at the same time, VoiceOver, other iPhones, and how the haptics feel.
