#!/bin/bash
# Deals the UI tests out to several machines, for the ui-tests workflow. It prints a JSON list with one entry for each
# machine: the names to give to scripts/ui-tests.sh.
# Usage: scripts/ui-test-parts.sh [TestClass | TestClass/testMethod ...]   Without a name it deals out all of them.
#   MACHINES: the most machines to use (default 4: a GitHub account gets 5 Macs at a time, and CI needs some too)
#   ENOUGH:   tests that are worth a machine of their own (default 6: a machine needs 14 minutes before its first test)
set -euo pipefail
cd "$(dirname "$0")/.."

# "Class/test" for each test, in the order of the files, so that the tests of a class stand together.
all=$(awk '
    match($0, /class [A-Za-z0-9_]+/) { class = substr($0, RSTART + 6, RLENGTH - 6) }
    match($0, /func test[A-Za-z0-9_]*\(\)/) { print class "/" substr($0, RSTART + 5, RLENGTH - 7) }
' UITests/*.swift)

# A test that is written in a way the lines above do not read, or that is in a subfolder, would never run.
written=$(grep -rhoE --include='*.swift' 'func +`?test[A-Za-z0-9_]*' UITests | grep -c .)
if [ "$written" -ne "$(grep -c . <<<"$all")" ]; then
    echo "error: UITests has $written test functions, but $(grep -c . <<<"$all") would run. Read them all in $0." >&2
    exit 1
fi

tests=$all
if [ $# -gt 0 ]; then
    tests=
    for name in "$@"; do
        found=$(awk -v name="$name" '$0 == name || index($0, name "/") == 1' <<<"$all")
        if [ -z "$found" ]; then
            echo "error: no UI test is called \"$name\"" >&2
            exit 1
        fi
        tests+=$found$'\n'
    done
fi

# Each test goes to the next machine in turn, so that the slow classes are spread over all of them. A test that was
# named twice runs once.
awk -v most="${MACHINES:-4}" -v enough="${ENOUGH:-6}" '
    NF && !seen[$0]++ { test[count++] = $0 }
    END {
        machines = int((count + enough - 1) / enough)
        if (machines > most) machines = most
        for (i = 0; i < count; i++) part[i % machines] = part[i % machines] (i < machines ? "" : " ") test[i]
        for (i = 0; i < machines; i++) list = list (i ? "," : "") "\"" part[i] "\""
        print "[" list "]"
    }
' <<<"$tests"
