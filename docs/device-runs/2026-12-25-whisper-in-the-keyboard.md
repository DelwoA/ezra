# Whisper in the keyboard itself, 25 December 2026

Can the keyboard write down a dictation alone, while Ezra is closed? iOS ends a keyboard on this iPhone that uses more than 77 MB.

## Setup

- iPhone 12 Pro Max (`iPhone13,4`), iOS 27.3.1, on the cable, Full Access on, Low Power Mode off. Ezra was closed in the app switcher
- Release builds of `main` at `d867b0a` with an experiment in the keyboard, which is not in the repository. The model was `small.en`, in the App Group
- First with WhisperKit 1.2.0, then with `EzraWhisper`. Known sentences came from files. Afterwards, a hidden web page recorded a sentence that a Mac said aloud
- The keyboard wrote its times and its memory (`phys_footprint`) into its own folder

## Steps

1. Tapped the microphone of the keyboard in the search field of Settings, once for each variant. The tap ran the experiment.
2. During the first preparation, left Settings for 20 seconds and came back.
3. Opened and closed the emoji page before one of the variants.
4. Read the notes on the Mac, and installed the usual build again.

## Result

With WhisperKit, the first sentence was right and used 68 to 72 MB. iOS ended the keyboard during the second one. With the decoder on the CPU, and with the smaller 217 MB version of the model, it ended the keyboard too.

With `EzraWhisper`, every text of a known sentence was right:

| | Measured |
|---|---|
| Memory before | 15 to 20 MB |
| First preparation, once for each installation | decoder 11 seconds, encoder 51 to 54 seconds, at most 36 MB |
| Loading later | 0.28 to 0.52 seconds |
| Text of 4.7 seconds of sound | 0.6 seconds |
| Text of 11.5 seconds | 1.3 to 1.6 seconds |
| Text of 73 seconds in one piece | 7.4 to 7.6 seconds |
| Memory with the model loaded | 44 to 45 MB, the same after 9 texts |
| With the microphone, and a draft about once a second | 48 to 52 MB, the same in two dictations |
| Shortly after the emoji page was open | 54 to 58 MB, for a moment 66 MB |
| A draft | 0.22 to 0.69 seconds |
| First sound after the tap | 0.4 to 0.7 seconds, 1.1 to 1.5 seconds when the web page was loaded for the first time |

## Surprises

- The preparation went on while another app was on the screen, and the text came when the keyboard was back.
- The weights of the model do not count as the keyboard's memory. iOS lists them as memory of the Neural Engine, about 485 MB.
- When the model was let go, 32 to 40 MB stayed in use for some seconds.
- In a quiet room, drafts invented a few words. The rule that keeps quiet pieces away from the model was not part of the experiment.

## Not shown

- How well a real voice is understood through the web page. The Mac spoke quietly, and only parts of its sentence were recognised.
- A call, the lock button or another app during a recording, a Bluetooth headset, Low Power Mode, and heat after many dictations.
