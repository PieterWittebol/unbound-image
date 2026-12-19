#!/usr/bin/env bash
# Tests for scripts/build-args.sh against the real and synthetic Dockerfiles.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
script="$root/scripts/build-args.sh"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

fail=0
bad() { echo "FAIL: $*" >&2; fail=$((fail + 1)); }

d1="sha256:$(printf 'a%.0s' {1..64})"
d2="sha256:$(printf 'b%.0s' {1..64})"

v="$("$script" version)"
[[ "$v" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || bad "real Dockerfile version '$v' is not x.y.z"
g="$("$script" digest)"
[[ "$g" =~ ^sha256:[0-9a-f]{64}$ ]] || bad "real Dockerfile digest '$g' is not a sha256"

printf 'FROM alpine:3.25@%s AS build\nARG UNBOUND_VERSION=9.8.7\nFROM alpine:3.25@%s\n' "$d1" "$d1" >"$tmp/ok"
[ "$(DOCKERFILE="$tmp/ok" "$script" version)" = "9.8.7" ] || bad "fixture version"
[ "$(DOCKERFILE="$tmp/ok" "$script" digest)" = "$d1" ] || bad "fixture digest"

printf 'FROM alpine:3.25@%s\nFROM alpine:3.25@%s\n' "$d1" "$d2" >"$tmp/two"
if DOCKERFILE="$tmp/two" "$script" digest 2>/dev/null; then bad "two digests were accepted"; fi

printf 'FROM alpine:3.25\n' >"$tmp/none"
if DOCKERFILE="$tmp/none" "$script" digest 2>/dev/null; then bad "unpinned FROM was accepted"; fi
if DOCKERFILE="$tmp/none" "$script" version 2>/dev/null; then bad "missing version was accepted"; fi
if "$script" bogus 2>/dev/null; then bad "unknown argument was accepted"; fi

[ "$fail" -eq 0 ] && echo "ok   build-args"
[ "$fail" -eq 0 ]
