#!/usr/bin/env bash
# Tests for .githooks/commit-msg in a throwaway repository, using
# documentation values as patterns only.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
# Never act on the repository this test may be started from (e.g. by a hook).
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE

fail=0
check() {
  local name="$1" want="$2" got="$3"
  if [ "$want" = "$got" ]; then
    echo "ok   $name"
  else
    echo "FAIL $name (want '$want', got '$got')"
    fail=1
  fi
}

cd "$work"
git init -q -b main .
mkdir scripts .githooks
cp "$root/scripts/check-private-markers.sh" scripts/
cp "$root/.githooks/commit-msg" .githooks/
git config core.hooksPath .githooks
git config commit.gpgsign false
export GIT_AUTHOR_NAME=Test GIT_AUTHOR_EMAIL=test@example.com
export GIT_COMMITTER_NAME=Test GIT_COMMITTER_EMAIL=test@example.com
export PRIVATE_MARKERS='198\.51\.100\.[0-9]+
example\.invalid'

commits() { git rev-list --count HEAD 2>/dev/null || echo 0; }

# A message with a marker is rejected; the output names file:line only.
rc=0
out="$(git commit -q --allow-empty -m 'Add a resolver' -m 'Listens on 198.51.100.7' 2>&1)" || rc=$?
check "marker message rejected" 1 "$([ "$rc" -ne 0 ] && echo 1 || echo 0)"
check "marker message not committed" 0 "$(commits)"
case "$out" in
  *COMMIT_EDITMSG:3*) check "output names file:line" yes yes ;;
  *) check "output names file:line" yes no ;;
esac
case "$out" in
  *198.51.100.7*) check "output hides the match" yes no ;;
  *) check "output hides the match" yes yes ;;
esac

# A clean message is accepted.
rc=0
git commit -q --allow-empty -m 'Add a resolver' -m 'Listens on the documented port' >/dev/null 2>&1 || rc=$?
check "clean message accepted" 0 "$rc"
check "clean message committed" 1 "$(commits)"

# A marker in the author identity is rejected too.
rc=0
GIT_AUTHOR_EMAIL=someone@example.invalid \
  git commit -q --allow-empty -m 'Tidy up' >/dev/null 2>&1 || rc=$?
check "marker identity rejected" 1 "$([ "$rc" -ne 0 ] && echo 1 || echo 0)"
check "marker identity not committed" 1 "$(commits)"

# No patterns at all fails closed.
rc=0
PRIVATE_MARKERS='' git commit -q --allow-empty -m 'Tidy up' >/dev/null 2>&1 || rc=$?
check "no patterns rejected" 1 "$([ "$rc" -ne 0 ] && echo 1 || echo 0)"
check "no patterns not committed" 1 "$(commits)"

exit "$fail"
