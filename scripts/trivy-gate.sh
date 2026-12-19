#!/usr/bin/env bash
# Scan an image for fixable HIGH/CRITICAL findings. Trivy never gets the
# Docker socket (that would be root on the host for the scanner image).
#
# usage: trivy-gate.sh <local-image>       image in the local Docker daemon:
#                                          exported with docker save and scanned
#                                          from a read-only tar
#        trivy-gate.sh --remote <ref>      registry image, pulled by Trivy itself
#
# Needs TRIVY_IMAGE: the pinned scanner image. TRIVY_EXIT_CODE (default 1) is
# the exit status when findings exist; scan.yml sets 10 so a finding differs
# from a scanner error. The tar goes to a fresh directory under $RUNNER_TEMP
# (or $TMPDIR) and is removed on exit.
set -euo pipefail

usage="usage: trivy-gate.sh <local-image> | trivy-gate.sh --remote <ref>"
remote=false
if [ "${1:-}" = "--remote" ]; then
  remote=true
  shift
fi
image="${1:?$usage}"
[ "$#" -eq 1 ] || { echo "$usage" >&2; exit 2; }
: "${TRIVY_IMAGE:?TRIVY_IMAGE is required}"

args=(image --no-progress --severity "HIGH,CRITICAL" --ignore-unfixed
  --exit-code "${TRIVY_EXIT_CODE:-1}")

if [ "$remote" = true ]; then
  exec docker run --rm "$TRIVY_IMAGE" "${args[@]}" --image-src remote "$image"
fi

tmp="$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/trivy-gate.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
docker save -o "$tmp/image.tar" "$image"
# The scanner may run as another user than the one that wrote the tar.
chmod 0755 "$tmp"
chmod 0644 "$tmp/image.tar"

rc=0
docker run --rm -v "$tmp:/scan:ro" "$TRIVY_IMAGE" "${args[@]}" \
  --input /scan/image.tar || rc=$?
exit "$rc"
