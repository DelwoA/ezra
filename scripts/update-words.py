#!/usr/bin/env python3
"""Makes the two word lists of the keyboard's suggestions by counting English sentences from Tatoeba.

words.txt holds common words and how common each is. next-words.txt holds which words usually follow another one or
two. No sentence ends up in either. Run it only to change the lists, then review the difference like code, and run
the tests of EzraFormatting: they look words up in these files.

Tatoeba exports the sentences every week, under CC BY 2.0 FR. The files say which export they were made from.
It needs a Mac, because the Mac's spelling checker sorts out what is not English.
Usage: scripts/update-words.py <eng_sentences.tsv.bz2>
Get the file from https://downloads.tatoeba.org/exports/per_language/eng/eng_sentences.tsv.bz2
"""

import bz2
import collections
import datetime
import math
import os
import pathlib
import re
import subprocess
import sys
import unicodedata

OUTPUT = pathlib.Path(__file__).parent.parent / "Keyboard/EzraKeyboard/Words"

# A word that comes less often than this in 1.3 million sentences is left to iOS's spelling checker.
FEWEST = 7
# How often the word or the two words in front must come before their followers mean anything.
FEWEST_BEFORE_ONE = 150
FEWEST_BEFORE_TWO = 300
FEWEST_TOGETHER = 8
# Three are shown after a space. The others help once the first letters of the next word are there: "how a" is "are".
MOST_FOLLOWERS = 9

# People and places that the site's authors use in thousands of made-up sentences. Those sentences are left out.
STOCK_NAMES = set(
    """tom mary sami ziri yanni rima layla mennad skura baya walid algeria algerian algerians algiers kabyle kabyles
    kabylie kabylia berber berbers tamazight tatoeba boston isabella linda martha sandra jessica amanda amelia melissa
    esperanto dan john jack fadil kalman""".split())

# Words with a capital inside a sentence. Names of people are not here: iOS gives the keyboard those of the user.
CAPITALISED = """
    I I'm I've I'll I'd Monday Tuesday Wednesday Thursday Friday Saturday Sunday January February March April June July
    August September October November December Christmas Easter Halloween Thanksgiving Ramadan Diwali Mr Mrs Ms Dr OK TV
    US USA UK EU UN CEO DVD CD PC AI ID GPS PDF ATM DNA FAQ ASAP FYI Google YouTube Facebook Instagram WhatsApp
    Twitter TikTok Netflix Amazon Apple Microsoft Wikipedia Uber Zoom Slack iPhone iPad iCloud FaceTime AirPods Mac
    Bluetooth Android English French German Spanish Italian Portuguese Dutch Swedish Norwegian Danish Finnish Polish
    Russian Ukrainian Greek Turkish Arabic Hebrew Hindi Tamil Sinhala Chinese Japanese Korean Thai Vietnamese Indonesian
    British Irish Scottish Welsh American Canadian Australian Mexican Brazilian Indian Asian African European America
    Canada Mexico Brazil Argentina Chile Britain England Scotland Ireland Wales France Germany Spain Portugal Italy
    Greece Turkey Russia Ukraine Poland Sweden Norway Denmark Finland Netherlands Belgium Switzerland Austria Hungary
    Israel Egypt Kenya Nigeria India Pakistan Bangladesh China Japan Korea Taiwan Thailand Vietnam Indonesia Malaysia
    Singapore Philippines Australia Zealand Europe Asia Africa London Paris Berlin Rome Madrid Tokyo Sydney Dubai
    Chicago California Texas Florida Washington Earth God Jesus Bible
    """.split()
# They come more often in examples for learners than in messages, so they never count more than this.
MOST_FOR_CAPITALISED = 600

# Words that people write in messages far more often than in examples for learners.
IN_MESSAGES = {
    "thanks": 9000, "sorry": 8000, "tonight": 5000, "hey": 8000, "hi": 8000, "yeah": 4000, "hello": 10000, "ok": 3000,
    "okay": 3000, "gonna": 2500, "email": 2000, "soon": 6000, "lol": 1500, "haha": 1500, "app": 1200, "wanna": 1200,
    "website": 900, "gotta": 800, "awesome": 800, "weekend": 2500, "laptop": 500, "keyboard": 500, "wifi": 500,
    "btw": 500, "omg": 500, "screenshot": 300, "congrats": 300, "password": 500, "iphone": 400, "login": 200,
    "whatsapp": 200, "instagram": 200, "asap": 200, "emoji": 200, "fyi": 100, "ipad": 150, "netflix": 150,
    "facetime": 100, "username": 100, "selfie": 100, "bluetooth": 100, "airpods": 60, "icloud": 60, "pls": 300,
    "thx": 200, "idk": 200, "tbh": 100, "brb": 100, "np": 100,
}

# A word that is typed in full is never called wrong, but none of these is ever offered.
NEVER_OFFERED = re.compile(
    r"""(mother|bull|horse|dumb|dip|bat|chicken|clusterf|ape)?(fuck|shit|crap|piss)\w*|cunts?|bitch\w*|bastards?|whor\w*
    |sluts?|slutty|dicks?|dickhead\w*|cocks?|cocksuck\w*|puss(y|ies)|tits?|titt\w+|boobs?|ass|asses|asshole\w*|arse\w*
    |jackass\w*|dumbass\w*|cum|cums|cumming|jizz|penis\w*|vagina\w*|dildos?|porn\w*|horny|orgasm\w*|masturbat\w*
    |blowjobs?|handjobs?|erections?|rape[ds]?|raping|rapists?|nigg\w+|fag|fags|faggot\w*|dykes?|retard\w*|spic|spics
    |chinks?|gooks?|kikes?|trann(y|ies)|wank\w*|twats?|molest\w*|pedophil\w*|paedophil\w*|incest\w*|nazis?|suicid\w*
    """, re.VERBOSE)

# Nobody wants the keyboard to bring these up. They are offered only once the user has begun to type them.
NEVER_NEXT = set(
    """kill kills killed killing killer die dies died dying dead death murder murdered murderer hate hates hated drunk sex
    sexy naked fat ugly stupid idiot idiots dumb crazy cancer gun guns shoot shot bomb war hell damn devil blood prison
    jail police thief lie liar lied lying steal stole stolen drugs drug poor fool foolish coward pregnant black white
    bullying bullies god earth french english japanese australia america""".split())

# What iOS's checker calls a word, but nobody means when they write to somebody.
NOT_WORDS = set("th st nd rd hie thy thee thou hath doth er em id".split())

# Written by hand, because messages differ from examples most here. The best guess comes first, and the counted words
# follow. "^" is the start of a sentence, "," follows a comma, "0" a number, and "*" everything that the list does not
# have.
BY_HAND = {
    "^": "Thanks I The", ",": "and but I", "0": "minutes days pm", "*": "and the to",
    "i": "have will don't", "the": "same other best", "my": "phone way friend", "we": "can are should",
    "hi": "there everyone I'm", "hello": "there everyone I'm", "hey": "there guys I'm", "yes": "I please that's",
    "yeah": "I that's it's", "no": "I problem need", "ok": "I thanks so", "okay": "I thanks so", "lol": "I that's yeah",
    "thanks": "for so again", "sorry": "for about I", "please": "let send don't", "good": "morning idea to night luck",
    "great": "idea job to", "happy": "birthday to with", "nice": "to day of", "sure": "thing I that",
    "send": "me it you", "sent": "you it the", "call": "me you the", "meeting": "at is tomorrow",
    "meet": "you at up", "tomorrow": "morning at is", "today": "is I at", "tonight": "at I is", "later": "today I on",
    "can_you": "please help send", "could_you": "please help send", "are_you": "free coming going",
    "see_you": "soon tomorrow there", "let_me": "know see check", "me_know": "if when what", "on_my": "way phone own",
    "my_way": "home to back", "on_the": "way phone other", "have_a": "great good nice", "a_great": "day time idea",
    "a_good": "day idea time", "a_nice": "day time weekend", "a_lot": "of more to", "good_morning": "everyone I how",
    "good_night": "and I everyone", "happy_birthday": "to and dear", "thank_you": "so for very",
    "love_you": "too so all", "miss_you": "too so all", "how_about": "you we tomorrow", "what_about": "you the tomorrow",
    "talk_to": "you him the", "talk_later": "today I and", "be_there": "in soon at", "i_will": "be send call",
    "running_late": "I sorry but", "you_so": "much many", "i'm_on": "my the it", "call_me": "when back later",
    "send_me": "the a your", "as_soon": "as", "looking_forward": "to", "looking_at": "the it my",
    "online": "and for is",
}
BY_HAND |= {day.lower(): "morning at is" for day in CAPITALISED if day.endswith("day")}

TOKEN = re.compile(r"[^\W\d_]+(?:'[^\W\d_]+)*|\d+")


class Counts:
    """Everything that is counted. Words are numbers here, because a million pairs of texts would fill the memory."""

    def __init__(self):
        self.ids = {}
        self.words = collections.Counter()
        self.forms = collections.defaultdict(collections.Counter)
        self.pairs = collections.Counter()
        self.triples = collections.Counter()
        self.sentences = 0

    def add(self, text):
        self.sentences += 1
        for sentence in re.split(r"[.!?]+[\"”)]*\s+", text):
            is_start = True
            for clause in re.split(r"[^\w' \-]+", sentence):
                before = second = None
                for token in TOKEN.findall(clause):
                    key = "0" if token[0].isdigit() else token.lower()
                    word = self.ids.setdefault(key, len(self.ids))
                    self.words[word] += 1
                    # The first word of a sentence always has a capital, which says nothing about the word.
                    if not is_start:
                        self.forms[word][token] += 1
                    if before is not None:
                        self.pairs[before << 17 | word] += 1
                    if second is not None:
                        self.triples[second << 34 | before << 17 | word] += 1
                    second, before, is_start = before, word, False
        if self.sentences % 300_000 == 0:
            self.drop_rare_triples(2)

    def drop_rare_triples(self, fewest):
        for key in [key for key, count in self.triples.items() if count < fewest]:
            del self.triples[key]


def count(path):
    counts = Counts()
    with bz2.open(path, "rt", encoding="utf-8") as lines:
        for line in lines:
            text = line.rstrip("\n").split("\t")[2].replace("’", "'").replace("‘", "'")
            if STOCK_NAMES.isdisjoint(token.lower().removesuffix("'s") for token in TOKEN.findall(text)):
                counts.add(text)
    counts.drop_rare_triples(FEWEST_TOGETHER)
    return counts


def misspelled(words):
    """The words that the Mac's spelling checker knows in neither American nor British English."""
    script = """
        ObjC.import('AppKit');
        const data = $.NSFileHandle.fileHandleWithStandardInput.readDataToEndOfFile;
        const words = $.NSString.alloc.initWithDataEncoding(data, $.NSUTF8StringEncoding).js.split('\\n');
        const checker = $.NSSpellChecker.sharedSpellChecker;
        const isWrong = (word, language) =>
            checker.checkSpellingOfStringStartingAtLanguageWrapInSpellDocumentWithTagWordCount(
                word, 0, language, false, 0, null).length > 0;
        words.filter(word => isWrong(word, 'en_US') && isWrong(word, 'en_GB')).join('\\n');"""
    command = ["osascript", "-l", "JavaScript", "-e", script]
    result = subprocess.run(command, input="\n".join(words), text=True, capture_output=True, check=True)
    return set(result.stdout.strip().split("\n"))


def choose_words(counts):
    """How the chosen words are written, and how often each comes."""
    written = {word.lower(): word for word in CAPITALISED}
    # Of all the words with 's, only these are more than a noun and its ending.
    with_s = set("it's that's he's she's what's there's let's here's who's where's how's when's today's".split())
    chosen = {}
    for key, word in counts.ids.items():
        count = counts.words[word]
        forms = counts.forms[word]
        is_name = sum(n for form, n in forms.items() if form[0].isupper()) * 2 > sum(forms.values())
        if key in written:
            # "March" and "may" are often no names.
            if is_name:
                chosen[key] = count if key[0] == "i" and key[:2] in ("i", "i'") else min(count, MOST_FOR_CAPITALISED)
        elif (count >= FEWEST and not is_name and key not in NOT_WORDS and key[0].isalpha()
                and (len(key) > 1 or key == "a") and (not key.endswith("'s") or key in with_s)):
            chosen[key] = count
    for key in misspelled([key for key in chosen if key not in written]):
        chosen.pop(key, None)
    chosen |= IN_MESSAGES
    forms = {key: written.get(key, key) for key in chosen}
    # "cafe" also finds "café".
    for key in list(chosen):
        plain = unicodedata.normalize("NFD", key).encode("ascii", "ignore").decode()
        if plain and plain not in chosen:
            chosen[plain], forms[plain] = chosen[key], forms[key]
    return chosen, forms


def level(count):
    """Ten more is twice as common."""
    return round(10 * math.log2(count))


def choose_next_words(counts, chosen, forms):
    keys = list(counts.ids)
    capitalised = {word.lower() for word in CAPITALISED}

    def can_follow(key):
        is_plain = key not in capitalised or key == "i" or key.startswith("i'")
        return key in chosen and is_plain and key not in NEVER_NEXT and not NEVER_OFFERED.fullmatch(key)

    def weight(key, count):
        # Messages are about you and me more often than about him and her.
        return count / 2 if key in ("he", "she", "his", "her", "him", "he's", "she's") else count

    followers = collections.defaultdict(list)
    for table in (counts.pairs, counts.triples):
        for combined, count in table.items():
            before, word = combined >> 17, keys[combined & 0x1FFFF]
            if count >= FEWEST_TOGETHER and can_follow(word):
                followers[before if table is counts.pairs else (before >> 17, before & 0x1FFFF)].append((count, word))

    def best(entries):
        entries = sorted(entries, key=lambda entry: (-weight(entry[1], entry[0]), entry[1]))
        return [forms[word] for _, word in entries[:MOST_FOLLOWERS]]

    result = {}
    for before, entries in followers.items():
        if isinstance(before, int) and counts.words[before] >= FEWEST_BEFORE_ONE and keys[before] in chosen:
            result[keys[before]] = best(entries)
    for before, entries in followers.items():
        if isinstance(before, int) or any(keys[word] not in chosen for word in before):
            continue
        first, second = before
        words = best(entries)
        # Worth a line of its own only if the word before the last one changes the two best guesses.
        if counts.pairs[first << 17 | second] >= FEWEST_BEFORE_TWO and words[:2] != result.get(keys[second], [])[:2]:
            result[f"{keys[first]}_{keys[second]}"] = words
    for key, words in BY_HAND.items():
        words = words.split()
        result[key] = (words + [word for word in result.get(key, []) if word not in words])[:MOST_FOLLOWERS]
    return result


def write(name, purpose, export, lines):
    header = [
        f"# {purpose}",
        "# Made by scripts/update-words.py. Counted in the English sentences of Tatoeba (https://tatoeba.org),",
        f"# export of {export}, CC BY 2.0 FR (https://creativecommons.org/licenses/by/2.0/fr/).",
        "# Changed: only counts are left, no sentences. Sorted by its bytes, because the keyboard searches it by halves.",
    ]
    text = "\n".join(header + sorted(lines, key=lambda line: line.split(" ")[0].encode()))
    (OUTPUT / name).write_text(text + "\n", encoding="utf-8")
    print(f"{name}: {len(lines)} lines, {len(text.encode()) + 1} bytes")


def main():
    path = sys.argv[1]
    export = datetime.date.fromtimestamp(os.path.getmtime(path)).isoformat()
    counts = count(path)
    print(f"{counts.sentences} sentences, {sum(counts.words.values())} words")
    chosen, forms = choose_words(counts)
    next_words = choose_next_words(counts, chosen, forms)
    OUTPUT.mkdir(exist_ok=True)
    write(
        "words.txt", "Common words: how common each is, and how it is written if that differs.", export,
        [
            f"{key} {0 if NEVER_OFFERED.fullmatch(key) else level(count)}"
            + ("" if forms[key] == key else f" {forms[key]}")
            for key, count in chosen.items()
        ])
    write(
        "next-words.txt", "What usually follows a word, or two words. The best guess comes first.", export,
        [f"{key} {' '.join(words)}" for key, words in next_words.items() if words])


if __name__ == "__main__":
    main()
