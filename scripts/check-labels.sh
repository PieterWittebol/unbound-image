#!/usr/bin/env bash
# Check the OCI labels of a built image against what the build was given.
# usage: check-labels.sh <image>   (needs SOURCE_URL and REVISION)
set -euo pipefail

image="${1:?usage: check-labels.sh <image>}"
: "${SOURCE_URL:?SOURCE_URL is required}"
: "${REVISION:?REVISION is required}"

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
version="$("$here/build-args.sh" version)"
digest="$("$here/build-args.sh" digest)"

check() {
  local got
  got="$(docker inspect -f "{{index .Config.Labels \"org.opencontainers.image.$1\"}}" "$image")"
  [ -n "$got" ] || { echo "label $1 is empty" >&2; exit 1; }
  [ "$got" = "$2" ] || { echo "label $1 is '$got', expected '$2'" >&2; exit 1; }
  echo "label $1 ok"
}
check source "$SOURCE_URL"
check revision "$REVISION"
check version "$version"
check base.digest "$digest"
