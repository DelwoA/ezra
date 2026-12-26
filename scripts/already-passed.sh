#!/bin/sh
# Says whether a pull request's run already checked exactly these files, so that a merge need not check them again.
#
#   sh scripts/already-passed.sh <owner/repo> <git tree> <workflow file>    prints "yes" or "no"
#
# On a pull request the workflow records the files it tests: an artifact named "tested-<git tree>" (what GitHub
# tests there is the pull request already merged into main). "yes" only when one single run has that record, and it is
# a pull request's run of this workflow and all of it passed. Anything else is "no", an answer that GitHub did not
# give included, so the checks then run as usual. The reason goes to standard error. Needs gh with GH_TOKEN.
set -u

repo=${1:?owner/repo} tree=${2:?git tree} workflow=${3:?workflow file}

answer() {
  echo "already-passed: $2" >&2
  echo "$1"
  exit 0
}

# Runs of a fork do not count: anybody can write what those record. With several runs it is not clear which result is
# the last one, because a run that is started again keeps its number.
run=$(gh api "repos/$repo/actions/artifacts?name=tested-$tree&per_page=100" --jq '[.artifacts[]
  | select(.expired | not) | .workflow_run | select(.repository_id == .head_repository_id) | .id]
  | unique | if length > 1 then "several" else .[0] // empty end') ||
  answer no "GitHub did not say which runs tested $tree"
[ -n "$run" ] || answer no "no pull request's run tested these files ($tree)"
[ "$run" != several ] || answer no "several runs tested these files ($tree)"

result=$(gh api "repos/$repo/actions/runs/$run" --jq '[.event, .conclusion, .path] | join(" ")') ||
  answer no "GitHub did not say how run $run ended"
[ "$result" = "pull_request success .github/workflows/$workflow" ] ||
  answer no "run $run tested these files, but it is not a pass of $workflow on a pull request: $result"
answer yes "run $run passed on the same files"
