#!/usr/bin/env bash
# Asserts the Renovate policy in renovate.json and validates it with Renovate.
# The jq assertions always run. The official validator needs npx and downloads
# the pinned renovate package; set SKIP_RENOVATE_VALIDATOR=1 to skip only it.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cfg="$root/renovate.json"
renovate_version="45.43.5"

fail=0
check() {
  local name="$1" want="$2" got="$3"
  if [ "$want" = "$got" ]; then
    echo "ok   $name"
  else
    echo "FAIL $name (want '$want', got '$got')"
    fail=1
  fi
}

if [ ! -f "$cfg" ]; then
  echo "FAIL renovate.json exists"
  exit 1
fi

q() { jq -r "$1" "$cfg"; }

if [ "${SKIP_RENOVATE_VALIDATOR:-0}" = "1" ]; then
  echo "skip renovate-config-validator (SKIP_RENOVATE_VALIDATOR=1)"
else
  if (cd "$root" && npx --yes --package "renovate@$renovate_version" \
    renovate-config-validator --strict renovate.json); then
    echo "ok   renovate-config-validator"
  else
    echo "FAIL renovate-config-validator"
    fail=1
  fi
fi

check "extends pinGitHubActionDigests" "true" \
  "$(q '.extends | index("helpers:pinGitHubActionDigests") != null')"
check "labels" '["dependencies"]' "$(q '.labels | tostring')"
check "schedule" '["at any time"]' "$(q '.schedule | tostring')"

# Unbound version manager.
unbound='.customManagers[] | select(.depNameTemplate == "NLnetLabs/unbound")'
check "unbound manager: datasource" "github-tags" "$(q "[$unbound][0].datasourceTemplate")"
check "unbound manager: file" '["/^Dockerfile$/"]' "$(q "[$unbound][0].managerFilePatterns | tostring")"
check "unbound manager: regex" 'ARG UNBOUND_VERSION=(?<currentValue>\S+)' "$(q "[$unbound][0].matchStrings[0]")"
check "unbound manager: extractVersion" '^release-(?<version>\d+\.\d+\.\d+)$' "$(q "[$unbound][0].extractVersionTemplate")"
check "unbound regex matches Dockerfile" "1.26.3" \
  "$(grep -E '^ARG UNBOUND_VERSION=' "$root/Dockerfile" | awk 'NR==1' | jq -Rr --arg re 'ARG UNBOUND_VERSION=(?<currentValue>\S+)' 'capture($re).currentValue')"

# Tool images pinned as image:tag@sha256:digest in workflows and scripts.
tools='.customManagers[] | select(.datasourceTemplate == "docker")'
check "tool image manager: one" "1" "$(q "[$tools] | length")"
check "tool image manager: files" '["/^\\.github/workflows/[^/]+\\.ya?ml$/","/^scripts/[^/]+\\.sh$/"]' \
  "$(q "[$tools][0].managerFilePatterns | tostring")"
tool_re="$(q "[$tools][0].matchStrings[0]")"
pinned=()
while IFS= read -r line; do
  pinned+=("$line")
done < <(cd "$root" && grep -hoE '[A-Za-z0-9./_-]+:[A-Za-z0-9._-]+@sha256:[0-9a-f]{64}' \
  .github/workflows/*.yml scripts/*.sh | sort -u)
check "tool images found to match" "true" "$([ "${#pinned[@]}" -ge 5 ] && echo true || echo false)"
for ref in "${pinned[@]}"; do
  got="$(printf 'X: %s\n' "$ref" | jq -Rr --arg re "$tool_re" \
    'capture($re) | "\(.depName):\(.currentValue)@\(.currentDigest)"' 2>/dev/null || true)"
  check "tool image regex matches ${ref%%@*}" "$ref" "$got"
done

# cosign must stay on 2.x: hosts verify with cosign 2.x.
cosign='.customManagers[] | select(.depNameTemplate == "sigstore/cosign")'
check "cosign manager: datasource" "github-releases" "$(q "[$cosign][0].datasourceTemplate")"
check "cosign manager: allowedVersions" "<3.0.0" \
  "$(q ".packageRules[] | select(.matchDepNames == [\"sigstore/cosign\"]) | .allowedVersions")"
cosign_re="$(q "[$cosign][0].matchStrings[0]")"
want_cosign="$(sed -n 's/^ *cosign-release: *//p' "$root/.github/workflows/publish.yml")"
check "cosign regex matches publish.yml" "$want_cosign" \
  "$(grep -E 'cosign-release:' "$root/.github/workflows/publish.yml" | jq -Rr --arg re "$cosign_re" 'capture($re).currentValue')"

# Automerge policy. Later rules win, so the major rule must come last.
rules='.packageRules'
check "non-major automerge" "true" \
  "$(q "[${rules}[] | select(.matchUpdateTypes != null and (.matchUpdateTypes | index(\"minor\") != null))][0] | .automerge and .platformAutomerge")"
check "non-major covers minor patch digest pin pinDigest" "true" \
  "$(q "[${rules}[] | select(.automerge == true)][0].matchUpdateTypes | (index(\"minor\") != null and index(\"patch\") != null and index(\"digest\") != null and index(\"pin\") != null and index(\"pinDigest\") != null)")"
check "major never automerges" "false" \
  "$(q "[${rules}[] | select(.matchUpdateTypes == [\"major\"])][0].automerge")"
check "major rule is last automerge rule" "true" \
  "$(q "([${rules} | to_entries[] | select(.value.automerge != null) | .key] | max) == ([${rules} | to_entries[] | select(.value.matchUpdateTypes == [\"major\"]) | .key][0])")"
# Effective hold: the last matching rule that sets minimumReleaseAge wins.
age_of() { # datasource depName updateType
  jq -r --arg ds "$1" --arg dn "$2" --arg ut "$3" '
    [.packageRules[]
     | select(.minimumReleaseAge != null)
     | select(.matchDatasources == null or (.matchDatasources | index($ds) != null))
     | select(.matchDepNames == null or (.matchDepNames | index($dn) != null))
     | select(.matchUpdateTypes == null or (.matchUpdateTypes | index($ut) != null))
     | .minimumReleaseAge] | last // "none"' "$cfg"
}
check "age: unbound minor" "1 day" "$(age_of github-tags NLnetLabs/unbound minor)"
check "age: unbound patch" "1 day" "$(age_of github-tags NLnetLabs/unbound patch)"
check "age: action patch" "3 days" "$(age_of github-tags actions/checkout patch)"
check "age: action major" "3 days" "$(age_of github-tags actions/checkout major)"
check "age: tool image minor" "3 days" "$(age_of docker rhysd/actionlint minor)"
check "age: base image digest" "3 days" "$(age_of docker alpine digest)"
check "age: cosign minor" "3 days" "$(age_of github-releases sigstore/cosign minor)"
check "age: pin is not held" "none" "$(age_of github-tags actions/checkout pinDigest)"
# GHCR, Quay and ECR expose no release timestamps; the default
# timestamp-required would hold those updates forever.
check "age rule: timestamp-optional" "timestamp-optional" \
  "$(q "[${rules}[] | select(.minimumReleaseAge == \"3 days\")][0].minimumReleaseAgeBehaviour")"
check "age rule precedes unbound rule" "true" \
  "$(q "([${rules} | to_entries[] | select(.value.minimumReleaseAge == \"3 days\") | .key][0]) < ([${rules} | to_entries[] | select(.value.minimumReleaseAge == \"1 day\") | .key][0])")"

exit "$fail"
