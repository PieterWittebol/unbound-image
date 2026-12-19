#!/usr/bin/env bash
# Tests for scripts/check-main-head.sh against a local bare remote.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
script="$root/scripts/check-main-head.sh"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE

fail=0
bad() { echo "FAIL: $*" >&2; fail=$((fail + 1)); }

g() { git -c user.name=Test -c user.email=test@example.com -c commit.gpgsign=false "$@"; }

git init -q --bare -b main "$work/remote.git"
git -C "$work/remote.git" config receive.denyDeleteCurrent ignore
g clone -q "$work/remote.git" "$work/clone" 2>/dev/null
cd "$work/clone"
g commit -q --allow-empty -m one
old="$(git rev-parse HEAD)"
g commit -q --allow-empty -m two
new="$(git rev-parse HEAD)"
g push -q origin HEAD:main

"$script" "$new" >/dev/null 2>&1 || bad "current HEAD of main was refused"
if "$script" "$old" >/dev/null 2>&1; then bad "an older commit was accepted"; fi
msg="$("$script" "$old" 2>&1 || true)"
[[ "$msg" == *"refusing to publish $old"* ]] || bad "refusal message does not name the commit"
if "$script" "${new:0:12}" >/dev/null 2>&1; then bad "a short SHA was accepted"; fi
if "$script" "$new" "$work/missing.git" >/dev/null 2>&1; then bad "an unreachable remote was accepted"; fi

# A remote without main is refused, even for a SHA it has.
g push -q origin HEAD:other
g push -q origin --delete main
if "$script" "$new" >/dev/null 2>&1; then bad "a remote without main was accepted"; fi

[ "$fail" -eq 0 ] && echo "ok   check-main-head"
[ "$fail" -eq 0 ]
