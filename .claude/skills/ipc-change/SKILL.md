---
name: ipc-change
description: Use when changing how the app and the keyboard talk to each other - the records in EzraIPC, the App Group files, HostSession, DictationClient, delivery and receipts, Darwin notifications or the handoff link. Covers what may change, the crash walk and the tests every change needs.
---

# Changing the IPC contract

The keyboard and the app are two processes. Either can stop between any two lines, and any notification can be lost. Section 5 of `ARCHITECTURE_AND_PLAN.md` is the contract. Change it first, then the code.

## Rules that do not bend

- Each file has one writer. The host writes through `HostStore` and `MemoryHost`, and the keyboard through `KeyboardStore` and `KeyboardMemoryStore`. Never give one of them a write for the other's file. Copies in `clipboard/` are the exception for deleting: the keyboard writes each one once, and once its time is over or its generation is retired, either process may delete it.
- A file says what is wanted or what is true. It is not an event, and reading it twice changes nothing.
- A notification means "read again". Put no meaning in it, and make sure everything still works without it.
- The result is written before the status that announces it.
- A result is inserted only after its receipt was created, and after reading the result again. A receipt outlives its result.
- In doubt, offer the chip. Never insert twice.
- A result never goes before its saved recording, and only `SoundDecision.decide` says what happens to a recording. A file that cannot be read is not damaged: leave everything as it is.
- A tap on the microphone never replaces a saved recording or a kept text (`keepUntil`), and never types a waiting text. It opens the sheet that says what waits. Only the sheet throws something away, after it has asked.
- An alarm in a good dictation is worse than one that comes half a second late. Only the loudness, or the host's silence, may say that a dictation has stopped.
- Text and audio live no longer than the table in section 5.6 says. Logs never contain them.

## Versions

- Adding an optional field: keep `IPCVersion.current`. Say in a comment what nil means, because an older process leaves it out.
- Removing a field that no current reader needs: keep `IPCVersion.current`. Decoding skips it in files from an older build, and the app and the keyboard always ship together. Add a test that reads an old file.
- Renaming a field, changing its meaning, or removing one that a reader still needs: raise `IPCVersion.current`. The other side then ignores the file, so check that both sides recover from that. It also drops a dictation that still waits, and Setup forgets that it saw the keyboard.
- Things the user typed, such as the glossary and the learned words, do not belong in versioned IPC files. An update would lose them.

## Steps

1. Update sections 5.2 to 5.6: fields, writer, lifetime, and a row in the table of crash cases.
2. Walk through the sequence. After each write, ask what the other side sees if this process stops here, if the signal is lost, and if the same step runs twice. Do the same for two keyboard processes at once.
3. Put decisions in `DictationClient`, `StoppedSheet` or `HostSession`, and for the clipboard history in `ClipboardClient` or `ClipboardHost`. The app and the keyboard only carry them out.
4. Write the tests below, using `TwoProcesses` in `Tests/EzraIPCTests`.
5. Update the rows in `docs/FEATURE_MAP.md`.

## Tests every change needs

- [ ] The normal way, from the tap to the inserted text.
- [ ] A crash of each process after each new write (`killHost`, `restartKeyboard`, `refresh(crashingAt:)`).
- [ ] The signal is lost (`losesSignals`), and it arrives twice.
- [ ] The step happens too late, or for an old request.
- [ ] A file that is missing, damaged, or from another version.
- [ ] A new step or state is added to the random walk in `NoDuplicateTests` and to the walk in `HandoffFlagTests`.
- [ ] Break the safeguard on purpose and see a test fail.

Then run `scripts/verify.sh`, and the UI tests on GitHub: `gh workflow run ui-tests.yml --ref <branch>`. Anything about suspension, memory or the handoff also needs the `device-proof` skill.
