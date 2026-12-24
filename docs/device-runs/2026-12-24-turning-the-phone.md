# The keyboard disappeared when the phone was turned, 24 December 2026

## Setup

- A test build with a recorder in the app and in the keyboard, which is in no pull request. It writes down how long the main thread gave no answer, and in which functions it was. Debug build, driven by UI tests over the cable, with made-up letters
- iPhone 12 Pro Max (`iPhone13,4`), iOS 27.3.1

## Steps

1. Opened the test field on the app's home page, typed two letters, turned the phone on its side or back, and measured the time until a key could be touched. Up to ten turns in a row.
2. The same with Apple's keyboard.
3. Both again with the plain search in `ActiveKeyboards.swift`.

## Result

| | Before | With the fix |
|---|---|---|
| Time after a turn until a key can be touched | 7 to 14 s | 0.6 to 0.7 s |
| Turns with a keyboard at the end, phone not hotter than "serious" | 6 of 6 | 10 of 10 |
| Turns with a keyboard at the end, thermal state "critical" | 4 of 5, then 0 of 1 | Not tried |
| Times the app's main thread gave no answer for 0.35 s or more | 131 in two runs, the longest at least 1.9 s | 0 |
| Apple's keyboard on the same page | 5.3 to 6.4 s | 0.8 to 0.9 s |

- In 127 of the 131 the app was in `ActiveKeyboards.firstResponder`, which looks for the text field that has the cursor. It runs each time a keyboard appears, changes or goes in the app's own test field.
- It used `lazy.compactMap(firstResponder).first`. That asks twice about the view it finds, and as the function calls itself, the work doubled with each level of the page.
- The keyboard's own main thread never stopped. iOS told it about the turn up to 1.8 s late, and after a long wait iOS showed no keyboard at all.
- Other apps never ran this code.
- The phone went from "nominal" to "serious" within about a minute of these turns. The search was part of the heat.
