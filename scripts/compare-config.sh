#!/usr/bin/env bash
# Fail unless the pushed image has exactly the config of the tested one
# (labels, user, entrypoint, healthcheck, ports, env, ...), and runs as
# 5335:5335 with an entrypoint.
# usage: compare-config.sh <tested-config.json> <pushed-config.json>
#   both: output of docker image inspect --format '{{json .Config}}'
set -euo pipefail

tested_file="${1:?usage: compare-config.sh <tested.json> <pushed.json>}"
pushed_file="${2:?usage: compare-config.sh <tested.json> <pushed.json>}"

norm() { jq -S 'select(type == "object" and length > 0)' "$1"; }
tested="$(norm "$tested_file")"
pushed="$(norm "$pushed_file")"
[ -n "$tested" ] || { echo "no config found for the tested image" >&2; exit 1; }
[ -n "$pushed" ] || { echo "no config found for the pushed image" >&2; exit 1; }

if [ "$tested" != "$pushed" ]; then
  echo "config mismatch: the pushed image is not the tested one" >&2
  diff <(printf '%s\n' "$tested") <(printf '%s\n' "$pushed") >&2 || true
  exit 1
fi

user="$(jq -r '.User // ""' <<<"$pushed")"
[ "$user" = "5335:5335" ] || { echo "pushed image user is '$user', expected 5335:5335" >&2; exit 1; }
jq -e '(.Entrypoint | type) == "array" and (.Entrypoint | length) > 0' <<<"$pushed" >/dev/null ||
  { echo "pushed image has no entrypoint" >&2; exit 1; }

echo "config matches: user $user, entrypoint $(jq -c .Entrypoint <<<"$pushed"), $(jq '.Labels | length' <<<"$pushed") labels"
