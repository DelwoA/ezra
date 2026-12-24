# The keyboard in a light and in a dark app, 24 December 2026

## Setup

- Commit 09bdbda, together with the open pull request for the hold-and-slide bar. Debug build, driven by a UI test over the cable
- iPhone 12 Pro Max (`iPhone13,4`), iOS 27.3.1, in light mode
- Ezra's own appearance: dark. Full Access on
- Before: the TestFlight build 5 of the same day, seen in Messages

## Steps

1. Opened Ezra and showed the keyboard under the test field.
2. Typed three letters, held 123 and slid to a sign, started a dictation and cancelled it.
3. Opened the search field of Settings and showed the keyboard there.

## Result

| Where | Build 5 | With the change |
|---|---|---|
| Ezra, dark | Dark keys, no edge | Dark keys, no edge |
| A light app | A black keyboard inside iOS's light grey | Light to the edges, no edge between it and iOS's grey |

Pass for the colours.

## Surprises

- iOS's frame around the keyboard is glass. In a light app, the page behind it shows through faintly around the top bar and the first row. In Ezra, whose page is nearly black, the surface behind the keys is about ten levels darker than in the design. Neither is part of this change.
