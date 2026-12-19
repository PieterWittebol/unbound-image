#!/usr/bin/env bash
# Scan an image (local or registry) for fixable HIGH/CRITICAL findings.
# usage: trivy-gate.sh <image>   (needs TRIVY_IMAGE: the pinned scanner image)
# TRIVY_EXIT_CODE (default 1) is the exit status when findings exist; scan.yml
# sets 10 so a finding differs from a scanner error.
set -euo pipefail

image="${1:?usage: trivy-gate.sh <image>}"
: "${TRIVY_IMAGE:?TRIVY_IMAGE is required}"

exec docker run --rm -v /var/run/docker.sock:/var/run/docker.sock \
  "$TRIVY_IMAGE" image --severity HIGH,CRITICAL --ignore-unfixed \
  --exit-code "${TRIVY_EXIT_CODE:-1}" "$image"
