#!/bin/bash
# Fails if a text promises again that a recording is never in a file. That was true until dictations outlived the app,
# and an old sentence comes back easily with a merge.
set -euo pipefail
cd "$(dirname "$0")/.."

old='never saved|not saved or sent|kept in memory only until|never written to storage'
old+='|audio stays in memory|audio is in memory until|dropped once it is transcribed'
found=$(git ls-files -co --exclude-standard -- '*.md' '*.swift' '*.plist' '*.xcstrings' project.yml |
    tr '\n' '\0' | xargs -0 grep -niHE "$old" 2>/dev/null || true)
if [ -n "$found" ]; then
    echo "error: a recording is in a file until its text is ready, see docs/PRIVACY.md" >&2
    cut -c1-240 <<<"$found" | sed 's/^/    /' >&2
    exit 1
fi
echo "Promises: ok"
