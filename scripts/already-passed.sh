#!/bin/sh
# Says whether the files of a commit on main already passed the checks, in the pull request that brought them.
#
#   sh scripts/already-passed.sh <owner/repo> <commit> <workflow file>    prints "yes" or "no"
#
# "yes" only when the pull request's last commit holds exactly the same files (the same git tree) and this workflow
# passed on it. Anything else is "no", an answer that GitHub did not give included, so the checks then run as usual.
# The reason goes to standard error. Needs gh with GH_TOKEN; a pause between two tries is ALREADY_PASSED_WAIT seconds.
set -u

repo=${1:?owner/repo} commit=${2:?commit} workflow=${3:?workflow file}

answer() {
  echo "already-passed: $2" >&2
  echo "$1"
  exit 0
}
tree_of() { gh api "repos/$repo/git/commits/$1" --jq .tree.sha; }

# GitHub links a merge to its pull request a moment after the push, so ask twice.
head=
for try in 1 2; do
  head=$(gh api "repos/$repo/commits/$commit/pulls" \
    --jq "[.[] | select(.merge_commit_sha == \"$commit\")][0].head.sha // empty") || head=
  [ -n "$head" ] && break
  [ "$try" = 1 ] && sleep "${ALREADY_PASSED_WAIT:-5}"
done
[ -n "$head" ] || answer no "no merged pull request found for $commit"

main_tree=$(tree_of "$commit") || main_tree=
head_tree=$(tree_of "$head") || head_tree=
[ -n "$main_tree" ] && [ -n "$head_tree" ] || answer no "could not read the files of $commit or $head"
[ "$main_tree" = "$head_tree" ] || answer no "main holds other files than the pull request's last commit"

passed=$(gh api "repos/$repo/actions/workflows/$workflow/runs?head_sha=$head&event=pull_request&status=success" \
  --jq .total_count) || passed=0
case "$passed" in
  '' | 0 | *[!0-9]*) answer no "the checks have not passed on $head" ;;
esac
answer yes "the same files passed on $head"
