#!/usr/bin/env python3
"""Writes the list of emoji for the keyboard, from Unicode's own data.

Run it only to move to a newer version of Unicode, then review the diff, and change the version in
THIRD_PARTY_NOTICES.md too. The names and the skin tones of Unicode's file stay out: iOS speaks the names, and
`Emoji.variants` makes the tones. This script stops if Unicode writes a tone in a way that `Emoji.variants` does not.
Usage: scripts/update-emoji-list.py
"""

import pathlib
import re
import textwrap
import urllib.request

VERSION = "18.0"
SOURCE = f"https://www.unicode.org/Public/{VERSION}.0/emoji/emoji-test.txt"
TARGET = pathlib.Path(__file__).parent.parent / "Packages/EzraKit/Sources/EzraFormatting/EmojiData.swift"

# iOS 18.0 is the oldest that the app runs on, and draws everything up to this version. The keyboard asks iOS about
# the rest.
DRAWN_EVERYWHERE = 15.1
# iOS does not draw this one in every region.
ALSO_ASK = {"\U0001F1F9\U0001F1FC"}

# In the order of the keyboard. "Component" holds the skin tones and hair, which are no emoji of their own.
GROUPS = {
    "smileys": "Smileys & Emotion",
    "people": "People & Body",
    "nature": "Animals & Nature",
    "food": "Food & Drink",
    "activity": "Activities",
    "travel": "Travel & Places",
    "objects": "Objects",
    "symbols": "Symbols",
    "flags": "Flags",
}

TONES = [chr(tone) for tone in range(0x1F3FB, 0x1F400)]
PICTURE_MARK = "\uFE0F"
PEOPLE = "\U0001F468\U0001F469\U0001F9D1"


def read(text):
    """Yields the group, the emoji and its version."""
    group = None
    for line in text.splitlines():
        if line.startswith("# group: "):
            group = line.removeprefix("# group: ")
        entry = re.match(r"([0-9A-F ]+?) *; fully-qualified +# \S+ E(\d+\.\d+) ", line)
        if entry:
            yield group, "".join(chr(int(code, 16)) for code in entry[1].split()), float(entry[2])


def with_tone(emoji, tone):
    """The same rule as `Emoji.variants`: after the first character, and after a second person."""
    rest = emoji[1:].removeprefix(PICTURE_MARK)
    return emoji[0] + tone + rest + (tone if rest and rest[-1] in PEOPLE else "")


def main():
    with urllib.request.urlopen(SOURCE) as response:
        rows = list(read(response.read().decode()))
    versions = {emoji: version for _, emoji, version in rows}
    plain = [row for row in rows if not any(tone in row[1] for tone in TONES)]
    assert {group for group, _, _ in plain} == set(GROUPS.values()), "Unicode has other groups now"

    # Every emoji with one and the same tone has to be one that the rule makes. Two people with two tones are left out.
    made = {with_tone(emoji, tone) for _, emoji, _ in plain for tone in TONES}
    for emoji in versions:
        assert len(set(emoji) & set(TONES)) != 1 or emoji in made, f"no rule makes {emoji}"

    def token(emoji, version):
        toned = [versions.get(with_tone(emoji, tone)) for tone in TONES]
        takes_tone = None not in toned
        assert takes_tone or toned == [None] * 5, f"{emoji} has only some tones"
        is_new = max([version] + (toned if takes_tone else [])) > DRAWN_EVERYWHERE or emoji in ALSO_ASK
        return emoji + "+" * takes_tone + "?" * is_new

    lines = [
        "// Made by scripts/update-emoji-list.py from emoji-test.txt. Do not edit.",
        f"// Unicode Emoji {VERSION}. Copyright © 1991-2026 Unicode, Inc. See THIRD_PARTY_NOTICES.md.",
        "",
        "extension EmojiGroup {",
        "    /// `+` stands behind an emoji that takes a skin tone, and `?` behind one that an older iOS may not draw.",
        "    var data: String {",
        "        switch self {",
    ]
    for name, group in GROUPS.items():
        tokens = " ".join(token(emoji, version) for owner, emoji, version in plain if owner == group)
        lines += [f"        case .{name}:", '            """']
        # An emoji is about two columns wide, so this many characters fill a line.
        lines += [f"            {line}" for line in textwrap.wrap(tokens, 60, break_on_hyphens=False)]
        lines.append('            """')
    lines += ["        }", "    }", "}", ""]
    TARGET.write_text("\n".join(lines))
    print(f"Wrote {len(plain)} emoji to {TARGET.name}")


if __name__ == "__main__":
    main()
