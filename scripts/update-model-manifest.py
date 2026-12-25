#!/usr/bin/env python3
"""Writes the model manifest: every file of every model, with its size and SHA-256.

Run it only to add a model or move a pin, then review the diff like code: the app trusts these hashes.
Hugging Face publishes SHA-256 for large files. This script downloads the small ones and hashes them.
Usage: scripts/update-model-manifest.py
"""

import hashlib
import json
import pathlib
import urllib.request

HUB = "https://huggingface.co"
OUTPUT = pathlib.Path(__file__).parent.parent / "Packages/EzraKit/Sources/EzraInference/Resources/models.json"

WEIGHTS = ("argmaxinc/whisperkit-coreml", "0f63a7800b00dd0226abd051b906c246e1907482")
TOKENIZER_FILES = ["config.json", "tokenizer.json", "tokenizer_config.json"]

# A fallback must be a smaller download. "minimumMemory" is the phone's advertised memory in GB.
MODELS = [
    {
        "id": "tiny.en",
        "name": "Tiny",
        "size": "tiny",
        "languages": "english",
        "minimumMemory": 0,
        "fallback": None,
        "folder": "openai_whisper-tiny.en",
        "tokenizer": ("openai/whisper-tiny.en", "87c7102498dcde7456f24cfd30239ca606ed9063"),
    },
    {
        "id": "base.en",
        "name": "Base",
        "size": "base",
        "languages": "english",
        "minimumMemory": 0,
        "fallback": "tiny.en",
        "folder": "openai_whisper-base.en",
        "tokenizer": ("openai/whisper-base.en", "911407f4214e0e1d82085af863093ec0b66f9cd6"),
    },
    {
        "id": "small.en",
        "name": "Small",
        "size": "small",
        "languages": "english",
        "minimumMemory": 4,
        "fallback": "base.en",
        "folder": "openai_whisper-small.en",
        "tokenizer": ("openai/whisper-small.en", "e8727524f962ee844a7319d92be39ac1bd25655a"),
    },
    {
        # OpenAI's v20240930 release of large-v3 is the one it calls "turbo".
        "id": "large-v3-v20240930_626MB",
        "name": "Large v3 Turbo",
        "size": "turbo",
        "languages": "multilingual",
        "minimumMemory": 8,
        "fallback": "small.en",
        "folder": "openai_whisper-large-v3-v20240930_626MB",
        "tokenizer": ("openai/whisper-large-v3", "06f233fe06e710322aca913c1bc4249a0d71fce1"),
    },
    {
        "id": "small",
        "name": "Small",
        "size": "small",
        "languages": "multilingual",
        "minimumMemory": 4,
        "fallback": "base.en",
        "folder": "openai_whisper-small",
        "tokenizer": ("openai/whisper-small", "973afd24965f72e36ca33b3055d56a652f456b4d"),
    },
]


def fetch(url):
    with urllib.request.urlopen(url, timeout=60) as response:
        return response.read()


def source(repository, commit, folder, wanted):
    tree = json.loads(fetch(f"{HUB}/api/models/{repository}/tree/{commit}/{folder}?recursive=true"))
    prefix = f"{folder}/" if folder else ""
    files = []
    for entry in sorted(tree, key=lambda entry: entry["path"]):
        path = entry["path"].removeprefix(prefix)
        if entry["type"] != "file" or not wanted(path):
            continue
        if "lfs" in entry:
            size, sha256 = entry["lfs"]["size"], entry["lfs"]["oid"]
        else:
            content = fetch(f"{HUB}/{repository}/resolve/{commit}/{entry['path']}")
            size, sha256 = len(content), hashlib.sha256(content).hexdigest()
        assert size == entry["size"], f"{repository}/{entry['path']} changed size"
        files.append({"path": path, "size": size, "sha256": sha256})
    return {"repository": repository, "commit": commit, "folder": folder, "files": files}


def main():
    models = []
    for model in MODELS:
        # Some folders also hold the uncompiled .mlpackage, which WhisperKit does not need.
        weights = source(*WEIGHTS, model["folder"], lambda path: ".mlpackage/" not in path)
        tokenizer = source(*model["tokenizer"], "", lambda path: path in TOKENIZER_FILES)
        assert len(tokenizer["files"]) == len(TOKENIZER_FILES), f"{model['id']}: tokenizer files missing"
        fields = {key: value for key, value in model.items() if key not in ("folder", "tokenizer")}
        models.append({**fields, "weights": weights, "tokenizer": tokenizer})
        size = sum(file["size"] for file in weights["files"] + tokenizer["files"])
        print(f"{model['id']}: {size / 1e6:.0f} MB")
    OUTPUT.write_text(json.dumps({"models": models}, indent=2) + "\n")


if __name__ == "__main__":
    main()
