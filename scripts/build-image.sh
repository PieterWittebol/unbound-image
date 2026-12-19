#!/usr/bin/env bash
# Build the image and load it into the local Docker daemon.
# usage: build-image.sh <tag> [extra buildx build arguments...]
# Needs SOURCE_URL and REVISION in the environment. Appends UNBOUND_VERSION
# and BASE_DIGEST to $GITHUB_ENV when that is set, for the steps that follow.
set -euo pipefail

tag="${1:?usage: build-image.sh <tag> [buildx args...]}"
shift
: "${SOURCE_URL:?SOURCE_URL is required}"
: "${REVISION:?REVISION is required}"

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
version="$("$here/build-args.sh" version)"
digest="$("$here/build-args.sh" digest)"

docker buildx build --load \
  --build-arg "UNBOUND_VERSION=$version" \
  --build-arg "BASE_DIGEST=$digest" \
  --build-arg "SOURCE_URL=$SOURCE_URL" \
  --build-arg "REVISION=$REVISION" \
  "$@" \
  -t "$tag" "$here/.."

if [ -n "${GITHUB_ENV:-}" ]; then
  {
    echo "UNBOUND_VERSION=$version"
    echo "BASE_DIGEST=$digest"
  } >> "$GITHUB_ENV"
fi
