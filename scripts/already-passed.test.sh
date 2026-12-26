#!/bin/sh
# Tests already-passed.sh against a stand-in of gh that answers from files, through the script's own jq filters
# (needs jq). Every doubt must end in "no", so that the checks run.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

cat >"$tmp/gh" <<'GH'
#!/bin/sh
[ "$1 $3" = "api --jq" ] || { echo "unexpected call: $*" >&2; exit 1; }
case "$2" in
  "repos/owner/repo/actions/artifacts?name=tested-tree1&per_page=100") body=$ARTIFACTS ;;
  repos/owner/repo/actions/runs/7) body=$RUN7 ;;
  repos/owner/repo/actions/runs/9) body=$RUN9 ;;
  *) echo "unexpected call: $*" >&2; exit 1 ;;
esac
[ "$body" = error ] && exit 1
printf '%s' "$body" | jq -r "$4"
GH
chmod +x "$tmp/gh"

# run id, repository the branch is in, expired
record() { printf '{"expired":%s,"workflow_run":{"id":%s,"repository_id":1,"head_repository_id":%s}}' "$3" "$1" "$2"; }
list() { old=$IFS; IFS=,; printf '{"artifacts":[%s]}' "$*"; IFS=$old; }
# event, conclusion, workflow file
run() { printf '{"event":"%s","conclusion":%s,"path":".github/workflows/%s"}' "$1" "$2" "$3"; }

passed=$(run pull_request '"success"' ci.yml)
failed_run=$(run pull_request '"failure"' ci.yml)
seven=$(record 7 1 false)
nine=$(record 9 1 false)

failed=0
# name, answer, records, how run 7 ended, how run 9 ended
check() {
  got=$(PATH="$tmp:$PATH" ARTIFACTS=$3 RUN7=$4 RUN9=${5:-error} \
    sh "$here/already-passed.sh" owner/repo tree1 ci.yml 2>/dev/null) || got="exit $?"
  if [ "$got" = "$2" ]; then echo "ok   $1"; else echo "FAIL $1: $got, not $2"; failed=1; fi
}
check "the same files, passed" yes "$(list "$seven")" "$passed"
check "no run tested these files" no "$(list)" "$passed"
check "the run failed" no "$(list "$seven")" "$failed_run"
check "the run is still going" no "$(list "$seven")" "$(run pull_request null ci.yml)"
check "one run passed, another failed" no "$(list "$seven" "$nine")" "$passed" "$failed_run"
check "an older run failed when it was started again" no "$(list "$nine" "$seven")" "$failed_run" "$passed"
check "two records of one run" yes "$(list "$seven" "$seven")" "$passed"
check "a fork's run" no "$(list "$(record 7 2 false)")" "$passed"
check "a run on main" no "$(list "$seven")" "$(run push '"success"' ci.yml)"
check "another workflow" no "$(list "$seven")" "$(run pull_request '"success"' other.yml)"
check "an expired record" no "$(list "$(record 7 1 true)")" "$passed"
check "GitHub does not say which runs" no error "$passed"
check "GitHub does not say how the run ended" no "$(list "$seven")" error
check "an answer that is not a list" no '{"message":"Not Found"}' "$passed"
exit $failed
