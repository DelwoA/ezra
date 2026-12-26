#!/bin/sh
# Tests already-passed.sh against a stand-in of gh: every doubt must end in "no", so that the checks run.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

cat >"$tmp/gh" <<'GH'
#!/bin/sh
case "$2" in
  */commits/main1/pulls) [ "$PULLS" = error ] && exit 1; echo "$PULLS" ;;
  */git/commits/main1) [ "$MAIN_TREE" = error ] && exit 1; echo "$MAIN_TREE" ;;
  */git/commits/head1) [ "$HEAD_TREE" = error ] && exit 1; echo "$HEAD_TREE" ;;
  */workflows/ci.yml/runs\?head_sha=head1\&event=pull_request\&status=success)
    [ "$RUNS" = error ] && exit 1; echo "$RUNS" ;;
  *) echo "unexpected call: $*" >&2; exit 1 ;;
esac
GH
chmod +x "$tmp/gh"

failed=0
# name, answer, pull request's last commit, files on main, files of the pull request, passed runs
check() {
  got=$(PATH="$tmp:$PATH" ALREADY_PASSED_WAIT=0 PULLS=$3 MAIN_TREE=$4 HEAD_TREE=$5 RUNS=$6 \
    sh "$here/already-passed.sh" owner/repo main1 ci.yml 2>/dev/null) || got="exit $?"
  if [ "$got" = "$2" ]; then echo "ok   $1"; else echo "FAIL $1: $got, not $2"; failed=1; fi
}
check "the same files, passed" yes head1 tree1 tree1 1
check "other files on main" no head1 tree1 tree2 1
check "the checks did not pass" no head1 tree1 tree1 0
check "a push without a pull request" no "" tree1 tree1 1
check "GitHub does not say which pull request" no error tree1 tree1 1
check "GitHub does not say which files are on main" no head1 error tree1 1
check "GitHub does not say either set of files" no head1 error error 1
check "GitHub does not say whether it passed" no head1 tree1 tree1 error
check "an answer that is not a number" no head1 tree1 tree1 null
exit $failed
