#!/usr/bin/env bash
# Smoke test: bash tests/smoke.sh <image-ref> <expected-unbound-version>
set -euo pipefail

image="${1:?usage: smoke.sh <image-ref> <expected-version>}"
expected="${2:?usage: smoke.sh <image-ref> <expected-version>}"
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# Same Alpine digest as the Dockerfile, so the helper is pinned too.
helper_base="$(grep -m1 '^FROM alpine' "$root/Dockerfile" | awk '{print $2}')"
helper_image="unbound-smoke-helper:$$"

containers=()
cleanup() {
  for c in "${containers[@]}"; do
    docker rm -f "$c" >/dev/null 2>&1 || true
  done
  docker rmi -f "$helper_image" >/dev/null 2>&1 || true
}
trap cleanup EXIT

fail() {
  echo "FAIL: $*" >&2
  exit 1
}
pass() { echo "PASS: $*"; }

run_opts=(
  --read-only
  --cap-drop ALL
  --security-opt no-new-privileges
  --tmpfs "/run/unbound:uid=5335,gid=5335,mode=0755"
)

# Optional: SMOKE_FORWARD_ADDR=<ip> forwards upstream queries to that recursive
# resolver (Unbound still validates DNSSEC itself). For networks that intercept
# iterative queries to the root servers; CI leaves it unset and resolves directly.
forward_conf="$(mktemp)"
trap 'rm -f "$forward_conf"; cleanup' EXIT
if [ -n "${SMOKE_FORWARD_ADDR:-}" ]; then
  printf 'forward-zone:\n  name: "."\n  forward-addr: %s\n' "$SMOKE_FORWARD_ADDR" >"$forward_conf"
else
  : >"$forward_conf"
fi
chmod 0644 "$forward_conf"

# Helper image with dig, built once.
printf 'FROM %s\nRUN apk add --no-cache bind-tools\n' "$helper_base" |
  docker build -q -t "$helper_image" - >/dev/null

cid="$(docker run -d "${run_opts[@]}" \
  -v "$root/tests/fixtures/test.conf:/etc/unbound/unbound.conf.d/test.conf:ro" \
  -v "$forward_conf:/etc/unbound/unbound.conf.d/forward.conf:ro" \
  "$image")"
containers+=("$cid")

status=""
for _ in $(seq 1 30); do
  status="$(docker inspect -f '{{.State.Health.Status}}' "$cid")"
  [ "$status" = healthy ] && break
  [ "$(docker inspect -f '{{.State.Running}}' "$cid")" = true ] || break
  sleep 2
done
[ "$status" = healthy ] || {
  docker logs "$cid" >&2 || true
  fail "container did not become healthy (status: $status)"
}

dig_in() {
  docker run --rm --network "container:$cid" "$helper_image" dig "$@"
}

# 1. Non-root user
user="$(docker inspect -f '{{.Config.User}}' "$image")"
[ "$user" = "5335:5335" ] || fail "image user is '$user', expected 5335:5335"
uids="$(docker top "$cid" -eo pid,uid | awk 'NR>1 {print $2}')"
grep -qx '5335' <<<"$uids" ||
  fail "process does not run as UID 5335"
pass "runs as 5335:5335"

# 2. Version
vout="$(docker exec "$cid" unbound -V)"
version="${vout%%$'\n'*}"
[ "$version" = "Version $expected" ] ||
  fail "unbound -V says '$version', expected 'Version $expected'"
pass "version $expected"

# 3. DNSSEC validation (ad flag on the root SOA)
out="$(dig_in @127.0.0.1 -p 5335 . SOA +dnssec)"
grep -q 'status: NOERROR' <<<"$out" || fail "root SOA not NOERROR"
flags="$(grep -E '^;; flags:' <<<"$out")"
grep -qw ad <<<"$flags" || fail "root SOA lacks the ad flag"
pass "DNSSEC validates (ad)"

# 4. Bogus domain must SERVFAIL
out="$(dig_in @127.0.0.1 -p 5335 dnssec-failed.org A)"
grep -q 'status: SERVFAIL' <<<"$out" || fail "dnssec-failed.org not SERVFAIL"
pass "bogus DNSSEC gives SERVFAIL"

# 5. Local data
out="$(dig_in @127.0.0.1 -p 5335 unbound-health.internal A +short)"
[ "$out" = "192.0.2.53" ] || fail "health name answered '$out'"
pass "mounted config is applied"

# 6. Logging to stderr
logs="$(docker logs "$cid" 2>&1)"
grep -q 'start of service' <<<"$logs" ||
  fail "no 'start of service' in docker logs"
pass "logs go to docker logs"

# 7. Broken config must exit non-zero within 10 s
bid="$(docker run -d "${run_opts[@]}" \
  -v "$root/tests/fixtures/broken.conf:/etc/unbound/unbound.conf.d/test.conf:ro" \
  "$image")"
containers+=("$bid")
exited=false
for _ in $(seq 1 10); do
  if [ "$(docker inspect -f '{{.State.Running}}' "$bid")" = false ]; then
    exited=true
    break
  fi
  sleep 1
done
[ "$exited" = true ] || fail "broken config did not stop the container within 10 s"
code="$(docker inspect -f '{{.State.ExitCode}}' "$bid")"
[ "$code" != 0 ] || fail "broken config exited 0"
pass "broken config exits non-zero ($code)"

# 8. base.digest label equals the digest pinned on both FROM lines
pinned="$(grep '^FROM alpine' "$root/Dockerfile" | sed 's/.*@\(sha256:[0-9a-f]*\).*/\1/' | sort -u)"
[ "$(wc -l <<<"$pinned")" -eq 1 ] || fail "FROM lines do not pin one digest: $pinned"
label="$(docker inspect -f '{{index .Config.Labels "org.opencontainers.image.base.digest"}}' "$image")"
[ "$label" = "$pinned" ] || fail "base.digest label '$label' != pinned '$pinned'"
pass "base.digest label matches the pinned digest"

# 9. No shell in the image
if docker run --rm --entrypoint /bin/sh "$image" -c true >/dev/null 2>&1; then
  fail "image contains /bin/sh"
fi
pass "image has no shell"

checkconf() {
  docker run --rm "${run_opts[@]}" --entrypoint unbound-checkconf "$@"
}

# 10. unbound-checkconf accepts the default config with a valid include
checkconf -v "$root/tests/fixtures/test.conf:/etc/unbound/unbound.conf.d/test.conf:ro" \
  -v "$forward_conf:/etc/unbound/unbound.conf.d/forward.conf:ro" \
  "$image" /etc/unbound/unbound.conf >/dev/null ||
  fail "unbound-checkconf rejected the default config with test.conf"
pass "unbound-checkconf accepts a valid config"

# 11. ... and rejects it with a broken include
if checkconf -v "$root/tests/fixtures/broken.conf:/etc/unbound/unbound.conf.d/test.conf:ro" \
  "$image" /etc/unbound/unbound.conf >/dev/null 2>&1; then
  fail "unbound-checkconf accepted broken.conf"
fi
pass "unbound-checkconf rejects a broken config"

# 12. A candidate piped in on stdin is checked without a shell in the image
# (how hosts validate a config before installing it).
checkconf -i "$image" /dev/stdin <"$root/tests/fixtures/test.conf" >/dev/null ||
  fail "unbound-checkconf /dev/stdin rejected test.conf"
if checkconf -i "$image" /dev/stdin <"$root/tests/fixtures/broken.conf" >/dev/null 2>&1; then
  fail "unbound-checkconf /dev/stdin accepted broken.conf"
fi
pass "unbound-checkconf validates a config piped to /dev/stdin"

echo "All checks passed"
