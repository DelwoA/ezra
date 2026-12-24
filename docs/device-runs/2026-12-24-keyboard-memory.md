# Memory of the keyboard, 24 December 2026

## Setup

- `main` at 340f213, together with the open pull requests for live words, the introduction and the suggested words. **Debug build**, driven by a UI test over the cable. A Release build is still to be measured
- iPhone 12 Pro Max (`iPhone13,4`), iOS 27.3.1, Full Access on
- The keyboard wrote its own numbers into Ezra's test field: `phys_footprint`, `os_proc_available_memory()` and the highest footprint since its start

## Steps

1. Opened the keyboard under Ezra's test field.
2. Typed two words with suggestions.
3. Opened the emoji and scrolled through all nine groups, then went back to the keys.
4. Did step 3 again.

## Result

| When | Used | Left | Highest so far |
|---|---|---|---|
| Fresh | 18.5 MB | 58.5 MB | 39 MB |
| After two words | 18.7 MB | 58.3 MB | 39 MB |
| After all emoji | 48.0 MB | 29.0 MB | 50 MB |
| After all emoji again | 47.8 MB | 29.2 MB | 50 MB |

- iOS allows this keyboard about 77 MB on this iPhone.
- Typing with suggestions is far inside the target of 30 MB. The peak of 45 MB is missed by 5 MB, and only by somebody who scrolls through every emoji there is. The second time adds nothing, so nothing leaks.

## Surprises

- The emoji leave about 29 MB behind. On a Mac it was 16 MB.
- The keyboard had already reached 39 MB at some moment before the first number. What needs that is not known. In a Release build it may be less.
