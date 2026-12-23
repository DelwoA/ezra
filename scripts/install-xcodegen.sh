#!/bin/bash
# Installs the pinned XcodeGen for CI and adds it to the path of later steps.
set -euo pipefail

version=2.49.1
sha256=85a9fc411a8d0c1679093b9cd56f6cc4d6b360758eb8a0819cc730e10730f63b

folder="${RUNNER_TEMP:?this script is for GitHub Actions}"
curl --fail --silent --show-error --location --retry 3 --output "$folder/xcodegen.zip" \
    "https://github.com/yonaskolb/XcodeGen/releases/download/$version/xcodegen.zip"
echo "$sha256  $folder/xcodegen.zip" | shasum --algorithm 256 --check
unzip -q "$folder/xcodegen.zip" -d "$folder"
echo "$folder/xcodegen/bin" >>"$GITHUB_PATH"
"$folder/xcodegen/bin/xcodegen" --version
