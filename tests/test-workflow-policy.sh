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
files=("$dir"/*.yml "$dir"/*.yaml)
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

  # Resolve YAML anchors/aliases once, so every check sees the real values.
  src="$(mktemp)"
  yq 'explode(.)' "$f" >"$src"

  # Top-level permissions must be exactly {}.
  if [ "$(yq -o=json -I=0 '.permissions' "$src")" != "{}" ]; then
    bad "$name" "top-level 'permissions: {}' is missing"
  fi

  # Every job declares its own permissions.
  while IFS= read -r job; do
    [ -n "$job" ] && bad "$name" "job '$job' has no permissions block"
  done < <(yq -r '.jobs | to_entries | .[] | select(.value.permissions == null) | .key' "$src")

  # Every uses: is owner/repo[/path]@<40-hex>.
  while IFS= read -r use; do
    [ -z "$use" ] && continue
    if ! [[ "$use" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+(/[A-Za-z0-9_./-]+)?@[0-9a-f]{40}$ ]]; then
      bad "$name" "uses '$use' is not pinned to a 40-hex commit SHA"
    fi
  done < <(yq -r '.. | select(tag == "!!map") | .uses | select(. != null)' "$src")

  # No pull_request_target trigger, in any of the three 'on:' shapes.
  on_json="$(yq -o=json -I=0 '.on' "$src")"
  if [[ "$on_json" == *pull_request_target* ]]; then
    bad "$name" "uses the pull_request_target trigger"
  fi

  # Only ubuntu-* runners.
  while IFS= read -r runner; do
    [ -z "$runner" ] && continue
    if ! [[ "$runner" =~ ^ubuntu- ]]; then
      bad "$name" "runs-on '$runner' is not an ubuntu-* runner"
    fi
  done < <(yq -r '.jobs[]["runs-on"] | .. | select(tag == "!!str")' "$src")

  # Permission scopes: no blanket read-all/write-all anywhere; the sensitive
  # write scopes only in the one job that needs them (parsed, not grepped, so
  # flow style and quoted keys are covered).
  scopes='[{"scope": "(top-level)", "p": .permissions}] + [.jobs | to_entries | .[] | {"scope": .key, "p": .value.permissions}] | .[] | select(.p != null)'
  while IFS=$'\t' read -r scope perm; do
    [ -z "$scope" ] && continue
    bad "$name" "'$scope' uses blanket permissions '$perm'"
  done < <(yq -r "$scopes | select(.p | tag == \"!!str\") | .scope + \"\t\" + .p" "$src")
  while IFS=$'\t' read -r scope key; do
    [ -z "$scope" ] && continue
    case "$key" in
      id-token | packages | attestations)
        if [ "$name" != "publish.yml" ] || [ "$scope" != "publish" ]; then
          bad "$name" "'$scope' has $key: write (only job 'publish' in publish.yml may)"
        fi
        ;;
      actions)
        if [ "$name" != "scan.yml" ] || [ "$scope" != "dispatch" ]; then
          bad "$name" "'$scope' has actions: write (only job 'dispatch' in scan.yml may)"
        fi
        ;;
    esac
  done < <(yq -r "$scopes | select(.p | tag == \"!!map\") | .scope as \$s | .p | to_entries | .[] | select(.value == \"write\") | \$s + \"\t\" + .key" "$src")

  rm -f "$src"
  if [ "$fail" -eq "$before" ]; then echo "ok   $name"; fi
done

[ "$fail" -eq 0 ]
