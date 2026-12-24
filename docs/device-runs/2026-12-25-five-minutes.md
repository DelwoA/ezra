# Five minutes of dictation behind another app, 25 December 2026

## Setup

- iPhone 12 Pro Max (`iPhone13,4`), iOS 27.3.1, on the cable and full, Full Access on, Low Power Mode off, model `small.en` already prepared
- Release build of `main` with changes that were not in it yet, and with notes about heat and gaps in the sound. A recording of made-up sentences took the place of what the microphone heard. The microphone itself was on
- Run A: live words as before, which end when the iPhone is seriously hot
- Run B: they end only at critical heat. On a warm iPhone the model rests for twice the time of a draft, on a seriously hot one for four times
- Run C, the rule that stayed: twice the time on any warm or hot iPhone, but a short rest after the last draft of a piece
- Before each run the iPhone rested for 5 to 7 minutes with a dim display, until iOS called it cool ("nominal")

## Steps

1. Tapped the microphone in the keyboard, in the search field of Settings. Ezra opened, and the test went back to Settings.
2. Let the recording speak for 4 minutes and 51 seconds, without a pause of more than a second.
3. Tapped the check mark and read the text in the search field.
4. In run C, read the page Live words test.

## Result

| | A | B | C |
|---|---|---|---|
| Heat "fair" after | 15 seconds | 35 seconds | 16 seconds |
| Heat "serious" after | 45 seconds | 1 minute 45 seconds | 1 minute 16 seconds |
| Heat "critical" | never | never | never |
| Live words in the pictures at 0:31, 1:01, 1:31, 2:01, 4:01 and 4:51 | only at 0:31 | in all six | in all six |
| Behind the voice | not measured | about 6 seconds at 4:01 and 11 at 4:51, counted in the pictures | median 3.7 seconds, longest 11.9, without the first words after a finished chunk |
| Longest gap between two pieces of sound | 0.12 seconds | 0.12 seconds | 0.12 seconds |
| Words in the text | 1,083 | 1,086 | 1,086 |
| Wrong words before the last sentence, which the check mark cut | none | one ("appeared" for "appear") | none |

More of run C: 115 drafts, one every 2.5 seconds, and none failed. The first words after a finished chunk were 6.4 seconds behind the voice (median of 11). Why the longest of the other delays was 11.9 seconds is not known. The text came 4.5 seconds after the check mark. The app used 91 MB, and at most 18 % of one core over a minute.

- The heat was noted every 10 seconds, so its times are up to 10 seconds late.
- A dictation that began on a hot iPhone, without the change, had no live words. Its text was complete too: 1,083 words, none wrong.

## Surprises

- A cool iPhone is seriously hot after about a minute of dictation. It stayed so for the rest of the five minutes, also in run A, where live words had ended. So recording and transcribing alone are enough to keep it hot.
- Longer rests made the words later than their length says: a finished piece took one whole draft and one whole rest before anything new was heard. That is why run C rests only after the newest words.
- The iPhone was on the cable. How hot it gets in a warm hand or in the sun is not measured.
