#!/usr/bin/env bash
# Fail unless <sha> is the current HEAD of main on the remote.
# usage: check-main-head.sh <sha> [remote]   (remote defaults to origin)
#
# publish.yml runs this before building and again before pushing: re-running
# an old workflow run would otherwise sign an old commit with the main
# identity and move `latest` back to it.
set -euo pipefail

sha="${1:?usage: check-main-head.sh <sha> [remote]}"
remote="${2:-origin}"

if ! [[ "$sha" =~ ^[0-9a-f]{40}$ ]]; then
  echo "check-main-head: '$sha' is not a full commit SHA" >&2
  exit 2
fi

out="$(git ls-remote --exit-code "$remote" refs/heads/main)" || {
  echo "check-main-head: cannot read refs/heads/main from $remote" >&2
  exit 1
}
head="${out%%[[:space:]]*}"
if ! [[ "$head" =~ ^[0-9a-f]{40}$ ]]; then
  echo "check-main-head: unexpected ls-remote output for main" >&2
  exit 1
fi

if [ "$head" != "$sha" ]; then
  echo "check-main-head: refusing to publish $sha: main is now at $head." >&2
  echo "Only the current HEAD of main is published; start a new run on main instead of re-running an old one." >&2
  exit 1
fi
echo "publishing the current HEAD of main ($sha)"
