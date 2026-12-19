#!/usr/bin/env bash
# Print one build input derived from the Dockerfile: version | digest.
# DOCKERFILE overrides the path (used by tests).
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
dockerfile="${DOCKERFILE:-$root/Dockerfile}"

case "${1:-}" in
  version)
    value="$(sed -n 's/^ARG UNBOUND_VERSION=//p' "$dockerfile" | awk 'NR==1')"
    [ -n "$value" ] || { echo "no UNBOUND_VERSION in Dockerfile" >&2; exit 1; }
    ;;
  digest)
    value="$(sed -n 's/^FROM alpine[^@]*@\(sha256:[0-9a-f]*\).*/\1/p' "$dockerfile" | sort -u)"
    if [ -z "$value" ] || [ "$(printf '%s\n' "$value" | wc -l)" -ne 1 ]; then
      echo "FROM lines must share exactly one pinned digest" >&2
      exit 1
    fi
    ;;
  *)
    echo "usage: build-args.sh version|digest" >&2
    exit 2
    ;;
esac
printf '%s\n' "$value"
