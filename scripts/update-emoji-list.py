#!/usr/bin/env python3
"""Writes the list of emoji for the keyboard, and the words that find them, from Unicode's own data.

Run it only to move to a newer version of Unicode, then review the diff, and change the versions in
THIRD_PARTY_NOTICES.md too. The names and the skin tones of Unicode's file stay out of the list: iOS speaks the names,
and `Emoji.variants` makes the tones. This script stops if Unicode writes a tone in a way that `Emoji.variants` does
not, and if an emoji has no words.

The words are Unicode's too, from CLDR. `EmojiWords` searches them, and its tests look words up in the file.

A second file for each language says which emoji the bar above the keys offers for a word or a name. See `OWN_NAMES`.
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

# What the bar above the keys offers for a word that was typed: one or two emoji, the better one first, and the words and
# names of up to three words that mean them. A wrong emoji beside every second word is worse than none. So a word that is
# also typed without meaning a picture stays out, and a common word gets in only by this list.
OWN_NAMES = {
    "en": """
✅ ☑️: check, checked, check mark, checkmark, tick, ticked, tick mark
✅: done, all done, finished, completed, correct, approved, confirmed, solved
❌: wrong, incorrect, cancel, cancelled, canceled, rejected
👍 ✅: yes, yep, yup, yeah
👎 ❌: no, nope
👌 👍: ok, okay
👌 💯: perfect
👍 🤝: agree, agreed
👍 👏: good job, nice work, good work, great job, great work
👍: thumbs up, sounds good, no problem
👎: thumbs down, dislike
👏 🎉: well done
👏: bravo, clap, clapping, applause
🙌: praise, hallelujah, hooray
🙌 ✋: high five
👊: fist bump, bro fist
👊 🥊: punch
🤝: deal, handshake, partnership, teamwork
🤞 🍀: good luck, best of luck
🤞: fingers crossed, hopefully
🍀: luck, lucky, clover, four leaf clover
💪: strong, strength, muscle, muscles, biceps
🏋️ 💪: gym, workout
✌️ 🕊️: peace
🤘: rock on
🫡: salute, respect, yes sir
👋: hello, hi, hey, bye, goodbye, good bye, bye bye, welcome, see you, see ya
🙏: thanks, thank you, thankful, grateful, gratitude, thx, pray, praying, prayer, amen, namaste, god bless
🙏 🥺: please, pls, plz
🙏 😔: sorry, so sorry, apologies, forgive me
🤷 🤔: maybe
🤷: idk, dunno, shrug, whatever, no idea, not sure
🤔: thinking, hmm, hmmm, wondering
🤦: mistake, facepalm, smh
🙄: eye roll, eyeroll
🤯: mind blown, mind blowing
💯: hundred percent, one hundred percent

❤️ 😍: love, loved, in love
❤️ 😘: love you, love u, i love you, ily
❤️: heart, red heart
🥺 ❤️: miss you, i miss you
💔: broken heart, heartbroken, heartbreak, breakup
😘 💋: kiss, kisses, kissing
😘 ❤️: xoxo
🤗 🫂: hug, hugging
🥰 😍: cute, adorable
😍 🤩: beautiful, gorgeous, stunning
🤩: awesome, amazing, fantastic, incredible
😮 🤩: wow
😱 😮: omg, oh my god
😱: shocked, terrified, horrified, scream, screaming
😮 😲: surprised, astonished
😨 😱: afraid, scared, fear, scary, frightened
😊 😃: happy, happiness, glad
😊 😁: smile, smiling
😂 🤣: lol, haha, hahaha, funny, laugh, laughing, hilarious
🤣 😂: lmao, rofl
😄 😁: hehe
😜 😂: joke, joking, just kidding, kidding, jk
😉: wink, winking
😏 😉: flirt, flirting
😢 😭: sad, cry, sadness
😭 😢: crying, tears, sob, sobbing
😔 😢: lonely
😞 😔: disappointed, depressed
😡 😠: angry, anger, mad, furious
🤬 😡: swearing
😒 🙄: annoyed, annoying, jealous, grumpy
🙄: ugh
😩 😫: exhausted, stressed, stress, stressful
🥱 😴: tired, bored, boring, sleepy, yawn
😴 💤: sleep, sleeping, asleep, nap
🌙 😴: good night, goodnight, sweet dreams
😬 😰: nervous, anxious, awkward
😟: worried, worry
😕: confused, confusing
🤪: crazy, silly
🥴: drunk, tipsy
😳 🙈: embarrassed, embarrassing
☺️ 🙈: shy
😇: innocent, blessed
😇 👼: angel
😈: evil, devil, wicked
😎: sunglasses, chill
🤓 🧠: smart, clever, intelligent, genius
🤓: nerd, geek
🤑 💰: rich, wealthy
🤫: secret, quiet, silence, shh
🤐: shut up
🤥: lying, liar
😋: delicious, hungry, tasty, yummy, yum
🤢 🤮: disgusting, gross, yuck, eww, ew, nausea
🤮: vomit, vomiting, puke
😅 🙈: oops, whoops
😮‍💨 😅: phew, relief, relieved
🤕: hurt, headache, injured, injury, ouch
😣 🤕: pain, painful
🤒 🤧: sick, fever, flu
🤧: sneeze, sneezing, bless you
😷: mask, face mask
😵‍💫 💫: dizzy
🥵 🔥: hot, so hot
🥶 ❄️: cold, freezing, so cold
🤡: clown
💩: poop, poo
👻 🎃: spooky

🎉 🥳: party, congrats, congratulations, celebrate, celebration, celebrating, yay, woohoo
🎂 🎉: birthday, happy birthday, birthday party, bday, happy bday
🥂 🎉: anniversary, happy anniversary
🥂 🍻: cheers
🎆 🥳: new year, new years, new year's, happy new year
🎄 🎅: christmas, xmas, merry christmas
🎅: santa
🎃 👻: halloween, happy halloween
🐣 🐰: easter, happy easter
💝 ❤️: valentine, valentines, valentine's day, valentines day
🪔: diwali, happy diwali
🌙 🕌: eid, eid mubarak, ramadan
🪷 🏮: vesak
🌕: poya
🎁: gift, presents
🎓: graduation, graduate, graduated, university, college
👰 💍: wedding, bride
💍: married, engaged, engagement, engagement ring, wedding ring, marry me
🏆 🥇: winner, champion, champions, championship
👑: king, queen, crown, royal
👶 🍼: baby, babies, newborn
👪: family
👵: grandmother, grandma, granny
👴: grandfather, grandpa
🧑‍⚕️ 🩺: doctor, nurse
🧑‍🏫: teacher
🧑‍🎓: student
👮 🚓: police, cop, cops
🧑‍⚖️ ⚖️: lawyer
⚖️: law, justice
🧑‍🍳: chef
🧑‍💻: programmer, programming, developer, coding, coder
🕵️: detective, spy
🧙: wizard, witch
👹: monster
👽 🛸: ufo, aliens
💃 🕺: dance, dancing
💇 ✂️: haircut
💆: massage, spa
💅: nails, manicure
💄: makeup, lipstick
🤰: pregnant, pregnancy

👀: eyes
👁️: eye
👂: ears
👄: mouth, lips
🦷: teeth, dentist
🧠: brain
👃: nose
🦵: leg
🦶: feet
🩸: blood
🦴: bones
💀: skeleton
🏃 💨: hurry, hurry up
🏃: running, jogging, marathon
🚶: walk, walking
🏊: swim, swimming
🧘: yoga, meditation, meditate
🏄 🌊: surfing
⛷️: skiing
🚴: cycling
🧗: climbing
🎣: fishing
🥾: hiking, hike
✍️: writing, write

🐶 🐕: dog, puppy, puppies, doggy
🐱 🐈: cat, kitten, kittens, kitty
🐴 🐎: horse
🐮 🐄: cow
🐷 🐖: pig
🐭 🐁: mouse
🐰 🐇: rabbit, bunny
🐵 🐒: monkey
🐯 🐅: tiger
🐻: bears
🐉 🐲: dragon
🐋 🐳: whale
🐟 🐠: fish
🐦: bird
🐥 🐣: chick
🐝 🍯: bee, honeybee
🍯 🐝: honey
🦕 🦖: dinosaur
🦛: hippo
🦏: rhino
🐢: tortoise
🐾: animals, paw, paws
🏏 🦗: cricket
🌳 🌲: tree, forest
🌸 🌷: flower
💐 🌸: flowers
🌹: roses, red rose
🌻: garden
🪴 🌱: plant
🍃: leaf
🍂 🍁: autumn
🌸 🌱: spring
☀️ 🏖️: summer
❄️ ☃️: winter, snow, snowing
☀️: sun, sunny, sunshine
☀️ ☕: good morning
🌅: sunrise
🌇 🌅: sunset
🌧️ ☔: rain, raining, rainy
⛈️ ⚡: storm, thunder, thunderstorm
⚡: lightning, electricity, energy
⛅ 🌤️: weather
☁️: cloud, cloudy
💨 🌬️: wind, windy
🌀: hurricane, typhoon
🌙 🌕: moon
🌙: night
⭐ 🌟: star
🪐: planet
🌍: world, earth, environment, climate
🔥: fire, on fire, lit, flame, flames
💧: water
🌊: sea, ocean, waves, flood
🏖️ 🌊: beach
🏖️ ✈️: holiday, holidays, vacation
🏝️: island
🏞️: river, lake
⛰️ 🏔️: mountain
♻️: recycle, recycling
🌱 🥗: vegan, vegetarian

🍽️ 😋: food, eat, eating, lunch, dinner, supper
🍽️: restaurant, dishes
🍳 🥐: breakfast
🍳 🧑‍🍳: cooking
☕: coffee, cappuccino, espresso, latte, cafe
🍵 🫖: tea, green tea
🍺 🍻: beer
🍷: wine, red wine
🍹 🍻: drinks
🍸 🍹: cocktail
🍾 🥂: champagne
🥃: whisky, whiskey
🥤: soda, smoothie, thirsty
🧋: boba
🧃 🥤: juice
🥛: milk
🍰 🎂: cake
🍕: pizza
🍔 🍟: burger, burgers, hamburger
🍟: fries, french fries
🍦 🍨: ice cream, icecream
🍩: donut
🍞 🥖: bread
🍞: toast
🧀: cheese
🥩 🍖: meat
🥩: steak
🍖 🔥: bbq, barbecue
🍗 🐔: chicken
🥚 🍳: egg
🍚 🍛: rice
🍛: curry
🍲 🥣: soup
🍝: pasta
🍜 🍝: noodles
🍜: ramen
🥗: salad
🍎 🍇: fruit
🍎 🍏: apple
🍊: oranges
🍇: grape
🍒: cherry
🫐: blueberry
🥝: kiwi
🥦 🥕: vegetables, veggies
🌽: corn
🌶️ 🥵: spicy
🌶️: chili, chilli
🥞: pancake
🥜: peanut
🍫: chocolate
🍬 🍭: sweets, candy
🧊: ice
🧂: salt
🔪: knife
🍴: fork

🏠 🏡: home, house
🏢: office, building, apartment
🏙️ 🌆: city
🏫 🎒: school
🏥: hospital
🏨: hotel
🏦: bank
⛪: church
🕌: mosque
🛕: temple
🏛️: museum
📚: library, study, studying, homework, books
📖 📚: book, reading
📝: exam, exams, test, notes, note
🎒: school bag, backpack
🚉: station, train station
🌉: bridge
🛣️: road, highway
🚦 🚗: traffic, traffic jam
🚗: car, driving
🚌: bus
🚆 🚂: train
🚕: taxi, cab
🚲: bike, bicycle
🏍️: motorbike, motorcycle
🚚 🚛: truck
⛵ 🚤: boat
🚢: ship, cruise
✈️: plane, airplane, aeroplane, flight, flying
✈️ 🛫: airport
✈️ 🧳: travel, trip, traveling, travelling
🧳: suitcase, luggage
🚀: rocket, launch
🗺️: map
📍: location, address
🏕️ ⛺: camping
🧺: picnic, laundry
⛽: petrol, gasoline

⏰: time, alarm, alarm clock, wake up
⏰ ⏳: deadline
⏳: waiting
🔔: notification, notifications
⏰ 🔔: reminder
📅: calendar
💡: idea, light bulb, lightbulb
💡 🔦: lamp
💰 💵: money
💵: cash, dollars
💸: expensive
🛍️ 🛒: shopping, shop
🛒: supermarket, groceries
📦 🚚: delivery, parcel
📦: box, package
🧾: invoice
🗳️: vote, election
📱: phone, iphone, smartphone, mobile
📞 ☎️: telephone
🤙 📞: call me
📧: email, emails
📬: mail
✉️ 💌: letter
💬: message, messages, chat, comment
📰: news, newspaper
📄: paper, document
📁: folder
💻 🖥️: computer
💻: laptop
⌨️ 🎹: keyboard
🛜 📶: wifi
📶: signal
🌐: internet, website
🔌 🔋: charger
🔑 🗝️: keys
🔑 🔒: password
🔒: locked, lock, security, privacy
🔓: unlocked, unlock
🔍: search, searching
🔧 🛠️: fix, repair, tools
⚙️: settings
🗑️: delete, trash, garbage, rubbish
🧹 🧼: cleaning
📊 📈: chart, graph
📈: growth
📊: statistics, presentation
📺: tv, television
📻: radio
📷 📸: camera, photo
📸 🖼️: picture, pictures
📹 🎥: video
🎬 🍿: movie, film, cinema
🎭: theater, theatre, drama
🎵 🎶: music, song
🎶: playlist, melody
🎤: sing, singing, karaoke, singer
🎤 🎶: concert
🎤 🎙️: microphone, mic
🎙️: podcast
🎧: headphones, earphones
🔊: loud, speaker, volume
🔇: mute, muted
🎹: piano
🎸: guitar
🥁: drums
🎮: game, gaming, gamer, video games
⚽ 🏈: football
⚽: soccer
🏀: basketball
⚾: baseball
🎾: tennis
🏉: rugby
🏓: table tennis
🥊: boxing
♟️: chess
🎲: dice
🎰: casino
🎯: goal, target
🧩: puzzle
🧸: toy, toys, teddy
🎨: art, artist, paint, painting
🖼️: art gallery
🔬 🧪: science, scientist
🧪: chemistry, experiment
🦠: virus, bacteria, covid
💊: medicine, pill, pills
💉: vaccine, vaccination, injection
🧻: toilet paper
🚿: shower
🛁: bath
🛁 🚽: bathroom
🛏️: bed
🛋️: sofa, couch
🚪: door
🪟: window
🪑: chair
☂️ ☔: umbrella
👓: glasses
👗: dress
🥻: saree, sarees
👕 👗: clothes
👕 👔: shirt
👟 👠: shoes
👟: sneakers
👠: heels
🩴: sandals, flip flops
👢: boots
🎩 🧢: hat
👖: trousers
🧥: coat, jacket
🧦: sock
🧤: glove
👜 🛍️: bag
💎: diamond, diamonds, jewel, treasure
✨: magic, magical, sparkle, shiny, glitter
💥: explosion, boom, bang, explode
🛑 ✋: stop
⚠️: danger, dangerous, warning, caution
🚨 🆘: emergency
🚨: alert
🆘: sos
🚫: forbidden, not allowed
🚬: cigarette, smoking
❓: question, questions
🔗: link
🐌: slow
🤖: robot
🔫: gun
🕊️: rip, rest in peace
☸️: buddha
✝️: jesus
""",
}

# Unicode's names of one word that people type without meaning the picture.
LEFT_OUT = {
    "en": """
bat breast-feeding briefs brick cancer clamp collision customs divide dvd fly gear guard hole hook information judge
khanda leo libra mage mate mechanic memo minus multiply oden om ophiuchus person pick plus prohibited ram
registered ring rose sake sari scroll seal seat splatter virgo watch wheel wing
""",
}
# Made by the rule for the plural, but no more of the same.
NO_PLURALS = {"en": "corrects his pleases springs stops times welcomes wrongs"}
# How many of the most common words get in only by `OWN_NAMES`.
COMMON = 1500

# What people call a country, beside the names that Unicode has. Only with a capital, like all countries.
OWN_COUNTRIES = {
    "en": {
        "\U0001F1FA\U0001F1F8": ["USA", "America"],  # 🇺🇸
        "\U0001F1EC\U0001F1E7": ["UK", "Britain", "Great Britain"],  # 🇬🇧
        "\U0001F3F4\U000E0067\U000E0062\U000E0065\U000E006E\U000E0067\U000E007F": ["England"],
        "\U0001F3F4\U000E0067\U000E0062\U000E0073\U000E0063\U000E0074\U000E007F": ["Scotland"],
        "\U0001F3F4\U000E0067\U000E0062\U000E0077\U000E006C\U000E0073\U000E007F": ["Wales"],
        "\U0001F1F3\U0001F1F1": ["Holland"],  # 🇳🇱
        "\U0001F1E6\U0001F1EA": ["UAE"],  # 🇦🇪
        "\U0001F1ED\U0001F1F0": ["Hong Kong"],  # 🇭🇰
        "\U0001F1F2\U0001F1F4": ["Macau"],  # 🇲🇴
    }
}
# Countries that are also names of people, or words at the start of a sentence.
NO_COUNTRIES = {"en": "Chad, Georgia, Jersey, Jordan, Réunion, UN, US"}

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


def annotations(language):
    """What Unicode has for each emoji: its name, and other words that fit."""
    entries = {}
    for folder, key in [("annotations-full/annotations", "annotations"),
                        ("annotations-derived-full/annotationsDerived", "annotationsDerived")]:
        entries |= json.loads(fetch(f"{WORDS_SOURCE}/cldr-{folder}/{language}/annotations.json"))[key]["annotations"]
    return entries


def write_words(language, emoji, entries, countries):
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
    write_lines(f"emoji-{language}.txt", lines)


def write_lines(name, lines):
    target = WORDS_TARGET / name
    target.write_text("\n".join(lines) + "\n")
    print(f"Wrote {target.stat().st_size // 1000} KB to {target.name}")


def name_key(name):
    """A word or a name as `EmojiNames` looks for it: in small letters, without accents, its words joined. None if
    nobody types it, because it has other signs or more than three words."""
    text = unicodedata.normalize("NFD", name.lower().replace("\u2019", "'"))
    text = unicodedata.normalize("NFC", re.sub("[\u0300-\u036F]", "", text))
    parts = text.split(" ")
    is_typed = all(all(sign == "'" or sign.isalpha() for sign in part) and part[:1].isalpha() for part in parts)
    return "_".join(parts) if is_typed and len(parts) <= 3 else None


def plural(word):
    if re.search("[^aeiou]y$", word):
        return word[:-1] + "ies"
    return word + ("es" if re.search("(s|x|z|ch|sh)$", word) else "s")


def emoji_names(language, emoji, entries, countries, levels):
    """One or two emoji for each word or name. `levels` says how common each word is."""
    common = set(sorted(levels, key=lambda word: -levels[word])[:COMMON])
    left_out = set(LEFT_OUT[language].split())
    names = {}
    for line in OWN_NAMES[language].split("\n"):
        if not line:
            continue
        meant, texts = line.split(": ")
        for text in texts.split(", "):
            key = name_key(text)
            assert key and key not in names, f"{text} is there twice, or nobody can type it"
            names[key] = meant.split(" ")
            assert len(names[key]) <= 2, f"{text} has too many emoji"
    own = set(names)
    for one in emoji:
        entry = entries.get(one) or entries[one.replace(PICTURE_MARK, "")]
        # A country is written with a capital, and comes below.
        key = None if one in countries else name_key(entry["tts"][0])
        if key and key not in common and key not in left_out: names.setdefault(key, [one])
    for key in list(names):
        many = plural(key)
        if "_" in key or many not in levels or many in NO_PLURALS[language].split():
            continue
        # Only a word that was chosen by hand brings a common one along.
        if many not in common or key in own: names.setdefault(many, names[key])
    for one in emoji:
        for country in countries.get(one, []) + OWN_COUNTRIES[language].get(one, []):
            key = name_key(country.split(" (")[0].replace("&", "and"))
            # The bird comes behind the country.
            if key and country not in NO_COUNTRIES[language].split(", "):
                names[CAPITAL + key] = [one] + [other for other in names.get(key, []) if other != one][:1]
    return names


# In front of a name that counts only with a capital. `EmojiNames` has the same.
CAPITAL = "^"


def write_names(language, emoji, entries, countries, token):
    words_file = (WORDS_TARGET / "words.txt").read_text().splitlines()
    levels = {line.split(" ")[0]: int(line.split(" ")[1]) for line in words_file if not line.startswith("# ")}
    names = emoji_names(language, emoji, entries, countries, levels)
    lines = [
        "# One or two emoji for a word or a name that was typed. ^ stands before one that needs a capital, + behind an",
        "# emoji that takes a skin tone, and ? behind one that an older iOS may not draw.",
        "# Made by scripts/update-emoji-list.py. Do not edit.",
        f"# Unicode CLDR {CLDR}. Copyright © 1991-2026 Unicode, Inc. See THIRD_PARTY_NOTICES.md.",
        "# Sorted by its bytes, because the keyboard searches it by halves.",
    ]
    lines += [" ".join([key, *map(token, names[key])]) for key in sorted(names, key=str.encode)]
    write_lines(f"emoji-names-{language}.txt", lines)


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
    emoji = [emoji for group in order for owner, emoji, _ in plain if owner == group]
    for language in LANGUAGES:
        entries, countries = annotations(language), country_names(language)
        write_words(language, emoji, entries, countries)
        write_names(language, emoji, entries, countries, lambda one: token(one, versions[one]))


if __name__ == "__main__":
    main()
