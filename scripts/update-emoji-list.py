#!/usr/bin/env python3
"""Writes the list of emoji for the keyboard, and the words that find them, from Unicode's own data.

Run it only to move to a newer version of Unicode, then review the diff, and change the versions in
THIRD_PARTY_NOTICES.md too. The names and the skin tones of Unicode's file stay out of the list: iOS speaks the names,
and `Emoji.variants` makes the tones. This script stops if Unicode writes a tone in a way that `Emoji.variants` does
not, and if an emoji has no words.

The words are Unicode's too, from CLDR. `EmojiWords` searches them, and its tests look words up in the file.
Usage: scripts/update-emoji-list.py
"""

import json
import pathlib
import re
import textwrap
import unicodedata
import urllib.request

VERSION = "18.0"
SOURCE = f"https://www.unicode.org/Public/{VERSION}.0/emoji/emoji-test.txt"
ROOT = pathlib.Path(__file__).parent.parent
TARGET = ROOT / "Packages/EzraKit/Sources/EzraFormatting/EmojiData.swift"

# The words that came out together with this version of the emoji.
CLDR = "49.0.0"
WORDS_SOURCE = f"https://raw.githubusercontent.com/unicode-org/cldr-json/{CLDR}/cldr-json"
# One file for each language, emoji-<language>.txt.
LANGUAGES = ["en"]
WORDS_TARGET = ROOT / "Keyboard/EzraKeyboard/Words"
# What people type and Unicode does not have.
OWN_WORDS = {
    "en": {
        "\U0001F1FA\U0001F1F8": "usa america american",  # 🇺🇸
        "\U0001F1EC\U0001F1E7": "great britain british english",  # 🇬🇧
        "\U0001F3F4\U000E0067\U000E0062\U000E0065\U000E006E\U000E0067\U000E007F": "english",  # 🏴󠁧󠁢󠁥󠁮󠁧󠁿
        "\U0001F1F3\U0001F1F1": "holland dutch",  # 🇳🇱
        "\U0001F1E6\U0001F1EA": "uae",  # 🇦🇪
        "\U0001F1E8\U0001F1ED": "swiss",  # 🇨🇭
        "\U0001F1F1\U0001F1F0": "lankan",  # 🇱🇰
        "\U0001F1EE\U0001F1F3": "indian",  # 🇮🇳
        "\U0001F1F0\U0001F1F7": "korean",  # 🇰🇷
        "\U0001F389": "congrats congratulations",  # 🎉
        "\U0001F914": "think",  # 🤔
        "\u274C": "wrong",  # ❌
        "\U0001F3B5": "song",  # 🎵
        "\U0001F485": "nails",  # 💅
        "\U0001F97B": "saree",  # 🥻
        "\U0001F469": "mum mom mother wife",  # 👩
        "\U0001F468": "dad father husband",  # 👨
        "\U0001F491": "boyfriend girlfriend",  # 💑
        "\U0001F386": "new year",  # 🎆
        "\U0001F973": "new year",  # 🥳
        "\U0001F423": "easter",  # 🐣
        "\U0001F430": "easter",  # 🐰
        "\U0001FA94": "diwali",  # 🪔
        "\U0001F319": "eid",  # 🌙
        "\U0001F54C": "eid",  # 🕌
        "\u2638\uFE0F": "buddha vesak",  # ☸️
        "\U0001FAB7": "vesak",  # 🪷
        "\u271D\uFE0F": "jesus",  # ✝️
        "\U0001F64F": "amen",  # 🙏
        "\U0001F4DD": "exam",  # 📝
        "\U0001F489": "vaccine vaccination",  # 💉
        "\U0001F3D6\uFE0F": "vacation",  # 🏖️
        "\u2708\uFE0F": "airport vacation",  # ✈️
    }
}

# iOS 18.0 is the oldest that the app runs on, and draws everything up to this version. The keyboard asks iOS about
# the rest.
DRAWN_EVERYWHERE = 15.1
# iOS does not draw this one in every region.
ALSO_ASK = {"\U0001F1F9\U0001F1FC"}

# In the order of the keyboard, with the groups of Unicode in each. "Component" holds the skin tones and hair, which are no emoji of their own.
GROUPS = {
    "smileys": ["Smileys & Emotion", "People & Body"],
    "nature": ["Animals & Nature"],
    "food": ["Food & Drink"],
    "activity": ["Activities"],
    "travel": ["Travel & Places"],
    "objects": ["Objects"],
    "symbols": ["Symbols"],
    "flags": ["Flags"],
}

# Where people know these from Apple's keyboard. Unicode has the hearts among the smileys, but the symbol of the group
# "Symbols" is a heart. Each entry: the emoji in their new order, the group of Unicode, and the emoji they come after.
MOVED = [
    ("❤️ 🩷 🧡 💛 💚 🩵 💙 💜 🖤 🩶 🤍 🤎 💔 ❤️‍🔥 ❤️‍🩹 ❣️ 💕 💞 💓 💗 💖 💘 💝 💟 💌", "Symbols", None),
    ("🙈 🙉 🙊", "Animals & Nature", "🐵"),
]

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


def moved(rows):
    """The rows with what `MOVED` says."""
    for text, group, before in MOVED:
        emoji = text.split()
        versions = {row[1]: row[2] for row in rows}
        rows = [row for row in rows if row[1] not in emoji]
        # The first of the group, or the one after `before`.
        place = next(at for at, row in enumerate(rows) if row[0] == group) if before is None else (
            next(at for at, row in enumerate(rows) if row[1] == before) + 1)
        rows[place:place] = [(group, one, versions[one]) for one in emoji]
    return rows


def with_tone(emoji, tone):
    """The same rule as `Emoji.variants`: after the first character, and after a second person."""
    rest = emoji[1:].removeprefix(PICTURE_MARK)
    return emoji[0] + tone + rest + (tone if rest and rest[-1] in PEOPLE else "")


def fetch(url):
    with urllib.request.urlopen(url) as response:
        return response.read().decode()


def words(*texts):
    """The words of these texts in small letters, without accents and signs, each once. `EmojiWords` does the same to
    what is typed."""
    text = unicodedata.normalize("NFD", " ".join(texts).lower())
    # Only the accents of Latin letters. In Sinhala, the signs above and below a letter are its vowels.
    # Without its stops, "U.S." is a word and not two.
    text = re.sub("[\u0300-\u036F'\u2019.]", "", text)
    text = unicodedata.normalize("NFC", text)
    kept = "".join(sign if unicodedata.category(sign)[0] in "LNM" else " " for sign in text)
    return list(dict.fromkeys(kept.split()))


def country_names(language):
    """The flag of each country, and all names that Unicode has for it, such as Türkiye and Turkey."""
    names = json.loads(fetch(f"{WORDS_SOURCE}/cldr-localenames-full/main/{language}/territories.json"))
    names = names["main"][language]["localeDisplayNames"]["territories"]
    flags = {}
    for code, name in names.items():
        letters = code.split("-")[0]
        if re.fullmatch("[A-Z]{2}", letters):
            flag = "".join(chr(0x1F1E6 + ord(letter) - ord("A")) for letter in letters)
            flags.setdefault(flag, []).append(name)
    return flags


def write_words(language, emoji):
    entries = {}
    for folder, key in [("annotations-full/annotations", "annotations"),
                        ("annotations-derived-full/annotationsDerived", "annotationsDerived")]:
        entries |= json.loads(fetch(f"{WORDS_SOURCE}/cldr-{folder}/{language}/annotations.json"))[key]["annotations"]
    countries = country_names(language)
    lines = [
        "# The words that find each emoji: those of its name, and behind the bar others that fit.",
        "# Made by scripts/update-emoji-list.py. Do not edit.",
        f"# Unicode CLDR {CLDR}. Copyright © 1991-2026 Unicode, Inc. See THIRD_PARTY_NOTICES.md.",
        "# In the order of the panel.",
    ]
    for text in emoji:
        entry = entries.get(text) or entries[text.replace(PICTURE_MARK, "")]
        name = words(*entry["tts"], *countries.get(text, []))
        assert name, f"{text} has no name in {language}"
        others = words(*entry.get("default", []), OWN_WORDS.get(language, {}).get(text, ""))
        others = [word for word in others if word not in name]
        lines.append(" ".join([text, *name, "|", *others]))
    target = WORDS_TARGET / f"emoji-{language}.txt"
    target.write_text("\n".join(lines) + "\n")
    print(f"Wrote {target.stat().st_size // 1000} KB to {target.name}")


def main():
    rows = moved(list(read(fetch(SOURCE))))
    versions = {emoji: version for _, emoji, version in rows}
    plain = [row for row in rows if not any(tone in row[1] for tone in TONES)]
    order = [group for groups in GROUPS.values() for group in groups]
    assert {group for group, _, _ in plain} == set(order), "Unicode has other groups now"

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
    for name, groups in GROUPS.items():
        tokens = " ".join(
            token(emoji, version) for group in groups for owner, emoji, version in plain if owner == group)
        lines += [f"        case .{name}:", '            """']
        # An emoji is about two columns wide, so this many characters fill a line.
        lines += [f"            {line}" for line in textwrap.wrap(tokens, 60, break_on_hyphens=False)]
        lines.append('            """')
    lines += ["        }", "    }", "}", ""]
    TARGET.write_text("\n".join(lines))
    print(f"Wrote {len(plain)} emoji to {TARGET.name}")
    for language in LANGUAGES:
        write_words(language, [emoji for group in order for owner, emoji, _ in plain if owner == group])


if __name__ == "__main__":
    main()
