#!/usr/bin/env bash
# Tests for scripts/compare-layers.sh with matching and mismatching fixtures.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
script="$root/scripts/compare-layers.sh"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

fail=0
bad() { echo "FAIL: $*" >&2; fail=$((fail + 1)); }

echo '["sha256:aa","sha256:bb"]' >"$tmp/tested"
echo '{"rootfs":{"type":"layers","diff_ids":["sha256:aa","sha256:bb"]}}' >"$tmp/single"
echo '{"linux/amd64":{"rootfs":{"diff_ids":["sha256:aa","sha256:bb"]}}}' >"$tmp/map"
echo '{"linux/amd64":{"rootfs":{"diff_ids":["sha256:aa","sha256:cc"]}},"linux/arm64":{"rootfs":{"diff_ids":["sha256:aa","sha256:bb"]}}}' >"$tmp/map-bad"
echo '{"rootfs":{"diff_ids":["sha256:bb","sha256:aa"]}}' >"$tmp/order"
echo '{"rootfs":{"diff_ids":["sha256:aa"]}}' >"$tmp/short"
echo '{"linux/arm64":{"rootfs":{"diff_ids":["sha256:aa","sha256:bb"]}}}' >"$tmp/other-platform"
echo '{}' >"$tmp/empty"
echo 'null' >"$tmp/null"

ok() { "$script" "$tmp/tested" "$tmp/$1" >/dev/null 2>&1 || bad "$1 should match"; }
no() { if "$script" "$tmp/tested" "$tmp/$1" >/dev/null 2>&1; then bad "$1 should be rejected"; fi; }

ok single
ok map
no map-bad
no order
no short
no other-platform
no empty
no null
if "$script" "$tmp/null" "$tmp/single" >/dev/null 2>&1; then bad "empty tested layers accepted"; fi

[ "$fail" -eq 0 ] && echo "ok   compare-layers"
[ "$fail" -eq 0 ]
