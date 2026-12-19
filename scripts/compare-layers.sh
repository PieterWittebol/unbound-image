#!/usr/bin/env bash
# Fail unless the pushed image has exactly the layers (diff IDs) of the tested one.
# usage: compare-layers.sh <tested-layers.json> <pushed-image.json>
#   tested: output of docker image inspect --format '{{json .RootFS.Layers}}' (array)
#   pushed: output of docker buildx imagetools inspect REF --format '{{json .Image}}'
#           (an image object, or a map keyed by platform for an index)
set -euo pipefail

tested_file="${1:?usage: compare-layers.sh <tested.json> <pushed.json>}"
pushed_file="${2:?usage: compare-layers.sh <tested.json> <pushed.json>}"
platform="${PLATFORM:-linux/amd64}"

tested="$(jq -c 'select(type == "array" and length > 0)' "$tested_file")"
pushed="$(jq -c --arg p "$platform" '(.[$p] // .) | .rootfs.diff_ids | select(type == "array" and length > 0)' "$pushed_file")"
[ -n "$tested" ] || { echo "no layers found in the tested image" >&2; exit 1; }
[ -n "$pushed" ] || { echo "no layers found in the pushed image for $platform" >&2; exit 1; }

if [ "$tested" != "$pushed" ]; then
  echo "layer mismatch: the pushed image is not the tested one" >&2
  echo "tested: $tested" >&2
  echo "pushed: $pushed" >&2
  exit 1
fi
echo "layers match: $(jq 'length' <<<"$tested") layers"
