#!/usr/bin/env bash
# Tests for scripts/compare-config.sh with matching and mismatching fixtures.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
script="$root/scripts/compare-config.sh"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

fail=0
bad() { echo "FAIL: $*" >&2; fail=$((fail + 1)); }

base='{"User":"5335:5335","Entrypoint":["unbound","-d"],"Labels":{"org.opencontainers.image.revision":"abc","org.opencontainers.image.version":"1.2.3"},"Healthcheck":{"Test":["CMD","unbound-control","status"],"Retries":3}}'
echo "$base" >"$tmp/tested"
echo "$base" | jq -c . >"$tmp/same"
# Same content, other key order: still a match.
echo "$base" | jq -c '{Labels, Healthcheck, Entrypoint, User}' >"$tmp/reordered"
echo "$base" | jq -c '.Labels["org.opencontainers.image.revision"] = "def"' >"$tmp/label"
echo "$base" | jq -c 'del(.Labels["org.opencontainers.image.version"])' >"$tmp/label-missing"
echo "$base" | jq -c '.User = "0:0"' >"$tmp/user"
echo "$base" | jq -c '.Entrypoint = ["sh"]' >"$tmp/entrypoint"
echo "$base" | jq -c 'del(.Healthcheck)' >"$tmp/healthcheck"
echo '{}' >"$tmp/empty"
echo 'null' >"$tmp/null"

ok() { "$script" "$tmp/tested" "$tmp/$1" >/dev/null 2>&1 || bad "$1 should match"; }
no() { if "$script" "$tmp/tested" "$tmp/$1" >/dev/null 2>&1; then bad "$1 should be rejected"; fi; }

ok same
ok reordered
no label
no label-missing
no user
no entrypoint
no healthcheck
no empty
no null

# Identical configs that are wrong in themselves are still rejected.
echo "$base" | jq -c '.User = "0:0"' >"$tmp/root-tested"
if "$script" "$tmp/root-tested" "$tmp/root-tested" >/dev/null 2>&1; then bad "root user accepted"; fi
echo "$base" | jq -c 'del(.Entrypoint)' >"$tmp/noep-tested"
if "$script" "$tmp/noep-tested" "$tmp/noep-tested" >/dev/null 2>&1; then bad "missing entrypoint accepted"; fi

[ "$fail" -eq 0 ] && echo "ok   compare-config"
[ "$fail" -eq 0 ]
