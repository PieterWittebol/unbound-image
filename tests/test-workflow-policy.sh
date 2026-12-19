#!/usr/bin/env bash
# Policy test for GitHub Actions workflows. Needs mikefarah yq.
# WORKFLOW_DIR overrides the directory (used to test the test against fixtures).
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
dir="${WORKFLOW_DIR:-$root/.github/workflows}"

fail=0
bad() {
  echo "FAIL $1: $2" >&2
  fail=$((fail + 1))
}

shopt -s nullglob
files=("$dir"/*.yml)
if [ "${#files[@]}" -eq 0 ]; then
  echo "FAIL: no workflows found in $dir" >&2
  exit 1
fi

for f in "${files[@]}"; do
  name="$(basename "$f")"
  before="$fail"

  if ! yq '.' "$f" >/dev/null 2>&1; then
    bad "$name" "not valid YAML"
    continue
  fi

  # Top-level permissions must be exactly {}.
  if [ "$(yq -o=json -I=0 '.permissions' "$f")" != "{}" ]; then
    bad "$name" "top-level 'permissions: {}' is missing"
  fi

  # Every job declares its own permissions.
  while IFS= read -r job; do
    [ -n "$job" ] && bad "$name" "job '$job' has no permissions block"
  done < <(yq -r '.jobs | to_entries | .[] | select(.value.permissions == null) | .key' "$f")

  # Every uses: is owner/repo[/path]@<40-hex>.
  while IFS= read -r use; do
    [ -z "$use" ] && continue
    if ! [[ "$use" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+(/[A-Za-z0-9_./-]+)?@[0-9a-f]{40}$ ]]; then
      bad "$name" "uses '$use' is not pinned to a 40-hex commit SHA"
    fi
  done < <(yq -r '.. | select(tag == "!!map") | .uses | select(. != null)' "$f")

  # No pull_request_target trigger, in any of the three 'on:' shapes.
  on_json="$(yq -o=json -I=0 '.on' "$f")"
  if [[ "$on_json" == *pull_request_target* ]]; then
    bad "$name" "uses the pull_request_target trigger"
  fi

  # Only ubuntu-* runners.
  while IFS= read -r runner; do
    [ -z "$runner" ] && continue
    if ! [[ "$runner" =~ ^ubuntu- ]]; then
      bad "$name" "runs-on '$runner' is not an ubuntu-* runner"
    fi
  done < <(yq -r '.jobs[]["runs-on"] | .. | select(tag == "!!str")' "$f")

  # Publish-only permissions.
  if [ "$name" != "publish.yml" ]; then
    if grep -Eq '^[[:space:]]*(id-token|packages)[[:space:]]*:[[:space:]]*write' "$f"; then
      bad "$name" "id-token/packages: write is only allowed in publish.yml"
    fi
  fi

  if [ "$fail" -eq "$before" ]; then echo "ok   $name"; fi
done

[ "$fail" -eq 0 ]
