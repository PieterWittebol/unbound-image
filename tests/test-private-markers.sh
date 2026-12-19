#!/usr/bin/env bash
# Tests for scripts/check-private-markers.sh, using documentation values only.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
script="$root/scripts/check-private-markers.sh"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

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
printf 'a\nb\nlisten 198.51.100.7\n' > fixture.txt
git add fixture.txt
patterns='198\.51\.100\.[0-9]+
example\.invalid'

# Hit: exit 1, stdout is exactly file:line, never the matched text.
rc=0
out="$(PRIVATE_MARKERS="$patterns" "$script")" || rc=$?
check "hit exit code" 1 "$rc"
check "hit output" "fixture.txt:3" "$out"
case "$out" in
  *198.51.100.7*) check "output hides match" no yes ;;
  *) check "output hides match" no no ;;
esac

# Explicit file arguments.
rc=0
out="$(PRIVATE_MARKERS="$patterns" "$script" fixture.txt)" || rc=$?
check "file arg exit code" 1 "$rc"
check "file arg output" "fixture.txt:3" "$out"

# File names with spaces.
printf 'x\nexample.invalid\n' > 'with space.txt'
git add 'with space.txt'
rc=0
out="$(PRIVATE_MARKERS="$patterns" "$script" 'with space.txt')" || rc=$?
check "space name exit code" 1 "$rc"
check "space name output" "with space.txt:2" "$out"

# Clean file: exit 0, no output.
git rm -q -f --cached fixture.txt 'with space.txt'
printf 'nothing to see\nPieterWittebol\n' > clean.txt
git add clean.txt
rc=0
out="$(PRIVATE_MARKERS='wittebol\.be' "$script")" || rc=$?
check "clean exit code" 0 "$rc"
check "clean output" "" "$out"

# No patterns at all: exit 2.
rc=0
PRIVATE_MARKERS="" "$script" >/dev/null 2>&1 || rc=$?
check "no patterns exit code" 2 "$rc"

# Patterns from .private-markers when the variable is unset.
printf '# comment\n\nexample\\.invalid\n' > .private-markers
printf 'example.invalid\n' > other.txt
rc=0
out="$(env -u PRIVATE_MARKERS "$script" other.txt)" || rc=$?
check "file patterns exit code" 1 "$rc"
check "file patterns output" "other.txt:1" "$out"

# CRLF pattern lines still hit.
printf 'secret-foo\n' > crlf.txt
rc=0
out="$(PRIVATE_MARKERS=$'secret-foo\r\n' "$script" crlf.txt)" || rc=$?
check "crlf exit code" 1 "$rc"
check "crlf output" "crlf.txt:1" "$out"

# Invalid pattern fails closed and leaks neither pattern nor match.
rc=0
out="$(PRIVATE_MARKERS=$'example\\.invalid\nsecret-(foo' "$script" crlf.txt other.txt 2>&1)" || rc=$?
if [ "$rc" -ne 0 ]; then check "invalid pattern fails" ok ok; else check "invalid pattern fails" nonzero "$rc"; fi
case "$out" in
  *secret-*) check "invalid pattern not echoed" no yes ;;
  *) check "invalid pattern not echoed" no no ;;
esac

exit "$fail"
