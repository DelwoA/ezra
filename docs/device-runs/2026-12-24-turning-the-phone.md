# The keyboard disappeared when the phone was turned, 24 December 2026

## Setup

- A test build with a recorder in the app and in the keyboard, which is in no pull request. It writes down how long the main thread gave no answer, and in which functions it was. Debug build, driven by UI tests over the cable, with made-up letters
- iPhone 12 Pro Max (`iPhone13,4`), iOS 27.3.1

## Steps

1. Opened the test field on the app's home page, typed two letters, turned the phone on its side or back, and measured the time until a key could be touched. Up to ten turns in a row.
2. The same with Apple's keyboard.
3. Both again with the plain search in `ActiveKeyboards.swift`.

Before the fix, the test looked for the key once after each turn. The first run with the fix stopped at turn 1, after half a second: most likely the keyboard was still moving. Since then the test looks again for up to 8 s. The ten turns below were measured that way.

## Result

| | Before | With the fix |
|---|---|---|
| Time after a turn until a key can be touched | 7 to 14 s | 0.6 to 0.7 s |
| Time after a turn until iOS told the keyboard about it | 3.2 to 6.4 s | 0.2 s |
| Turns with a keyboard at the end | 10 of 12 | 10 of 10 |
| Times the app's main thread gave no answer for 0.35 s or more | 59 in two runs, the longest 3.1 s | 1 in seven starts, 0.5 s, while the app started |
| Apple's keyboard on the same page | 5.3 to 6.4 s | 0.8 to 0.9 s |

- In 57 of the 59 the app was in `ActiveKeyboards.firstResponder`, which looks for the text field that has the cursor. It runs each time a keyboard appears, changes or goes in the app's own test field.
- It used `lazy.compactMap(firstResponder).first`. That asks twice about the view it finds, and as the function calls itself, the work doubled with each level of the page.
- The keyboard's own main thread never stopped.
- The two turns without a keyboard were the fifth of one run and the only one of the next. The phone's thermal state was "critical" in the second; the recorder did not write it down in the first. At "serious", the old code kept the keyboard 6 of 6 times.
- That the keyboard went away because the app gave no answer is a conclusion, not a measurement: iOS does not say why it shows none. With the fix, no turn was tried at "critical".
- Other apps never ran this code.
- The phone went from "nominal" to "serious" within about a minute of these turns. The search probably had a part in that.
