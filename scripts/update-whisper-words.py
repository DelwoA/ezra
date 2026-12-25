#!/usr/bin/env python3
"""Makes the word table of Packages/EzraWhisper from Whisper's tokenizer.

The keyboard turns Whisper's tokens into text with it. The tokenizer's own file is 2.4 MB of JSON and takes 10 MB of
memory, which a keyboard does not have. The table is read from the disk, a few bytes at a time.

All models that know only English share one tokenizer. The script checks that against the model manifest.
Usage: scripts/update-whisper-words.py <tokenizer.json>
Get the file from https://huggingface.co/openai/whisper-small.en, at the commit in the manifest.
"""

import hashlib
import json
import pathlib
import struct
import sys

ROOT = pathlib.Path(__file__).parent.parent
MANIFEST = ROOT / "Packages/EzraKit/Sources/EzraInference/Resources/models.json"
OUTPUT = ROOT / "Packages/EzraWhisper/Sources/EzraWhisper/Resources/english.words"
VERSION = 1


def letters_to_bytes():
    """The tokenizer writes each byte as one letter that can be seen. This is GPT-2's table for it."""
    seen = [*range(33, 127), *range(161, 173), *range(174, 256)]
    unseen = [byte for byte in range(256) if byte not in seen]
    return {chr(byte): byte for byte in seen} | {chr(256 + place): byte for place, byte in enumerate(unseen)}


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    contents = pathlib.Path(sys.argv[1]).read_bytes()
    known = {
        file["sha256"]
        for model in json.loads(MANIFEST.read_text())["models"]
        if model["languages"] == "english"
        for file in model["tokenizer"]["files"]
        if file["path"] == "tokenizer.json"
    }
    if known != {hashlib.sha256(contents).hexdigest()}:
        sys.exit("error: this is not the tokenizer of all English models in the manifest")

    tokenizer = json.loads(contents)
    letters = letters_to_bytes()
    # A sign such as the end of the text is no word.
    signs = {token["content"] for token in tokenizer["added_tokens"]}
    vocabulary = sorted(tokenizer["model"]["vocab"].items(), key=lambda item: item[1])
    if [token for _, token in vocabulary] != list(range(len(vocabulary))):
        sys.exit("error: there are gaps between the tokens")
    words = [b"" if word in signs else bytes(letters[letter] for letter in word) for word, _ in vocabulary]

    offsets = [0]
    for word in words:
        offsets.append(offsets[-1] + len(word))
    OUTPUT.parent.mkdir(exist_ok=True)
    OUTPUT.write_bytes(
        b"EZWT" + struct.pack(f"<II{len(offsets)}I", VERSION, len(words), *offsets) + b"".join(words))
    print(f"{len(words)} words, {OUTPUT.stat().st_size} bytes")


main()
