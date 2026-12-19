#!/usr/bin/env bash
# Scan files for private markers without ever printing the matched text.
#
# Usage: check-private-markers.sh [FILE...]
#   Patterns (extended regex, one per line; blank lines and # comments are
#   ignored) come from $PRIVATE_MARKERS if set, else from ./.private-markers.
#   With no FILE arguments, all tracked files (git ls-files) are scanned.
#   Prints "file:line" per hit. Exit 0: clean, 1: hit, 2: no patterns.
set -euo pipefail

patterns="$(mktemp)"
trap 'rm -f "$patterns"' EXIT
chmod 600 "$patterns"

if [ -n "${PRIVATE_MARKERS:-}" ]; then
  printf '%s\n' "$PRIVATE_MARKERS" | tr -d '\r' > "$patterns"
elif [ -f .private-markers ]; then
  tr -d '\r' < .private-markers > "$patterns"
fi

# Drop blank lines and comments: an empty pattern would match every line.
filtered="$(mktemp)"
trap 'rm -f "$patterns" "$filtered"' EXIT
chmod 600 "$filtered"
grep -vE '^[[:space:]]*(#|$)' "$patterns" > "$filtered" || true

if [ ! -s "$filtered" ]; then
  echo "check-private-markers: no patterns available" >&2
  exit 2
fi

# Fail closed on an invalid pattern; never let grep print the pattern.
vrc=0
grep -E -f "$filtered" /dev/null >/dev/null 2>&1 || vrc=$?
if [ "$vrc" -ge 2 ]; then
  echo "check-private-markers: invalid pattern in marker list" >&2
  exit 2
fi

files=()
if [ "$#" -gt 0 ]; then
  files=("$@")
else
  while IFS= read -r -d '' f; do
    files+=("$f")
  done < <(git ls-files -z)
fi

status=0
for f in "${files[@]+"${files[@]}"}"; do
  [ -f "$f" ] || continue
  grc=0
  out="$(grep -InE -f "$filtered" -- "$f" 2>/dev/null)" || grc=$?
  if [ "$grc" -ge 2 ]; then
    echo "check-private-markers: grep failed on a file" >&2
    exit 2
  fi
  lines="$(printf '%s\n' "$out" | cut -d: -f1)"
  [ "$grc" -eq 0 ] || lines=""
  if [ -n "$lines" ]; then
    while IFS= read -r n; do
      printf '%s:%s\n' "$f" "$n"
    done <<< "$lines"
    status=1
  fi
done
exit "$status"
