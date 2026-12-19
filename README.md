# unbound-image

A minimal container image for the [Unbound](https://nlnetlabs.nl/projects/unbound/about/)
validating, recursive DNS resolver.

- Unbound is built from the official NLnet Labs release tarball. The build
  fails unless the tarball's GPG signature verifies against the NLnet Labs
  release signing key committed in this repository.
- Multi-stage build on a pinned Alpine base; the runtime image is built FROM
  scratch (no shell, no busybox, no apk) and holds only Unbound
  (`unbound`, `unbound-checkconf`, `unbound-control`), its libraries, the
  DNSSEC root trust anchor, the CA certificate bundle, Alpine's release files
  and signing keys, and the apk package database (metadata only, so scanners
  can see which packages are in the image).
- Runs as a non-root user, listens on port 5335 (TCP and UDP), amd64 only.

## Building locally

```bash
digest="$(sed -n 's/^FROM alpine[^@]*@\(sha256:[0-9a-f]*\).*/\1/p' Dockerfile | sort -u)"
docker build --build-arg BASE_DIGEST="$digest" -t unbound-image:test .
bash tests/smoke.sh unbound-image:test <unbound-version>
```

On a network that intercepts iterative queries to the root servers, run the
smoke test with `SMOKE_FORWARD_ADDR=<resolver IP>`; Unbound then forwards to
that resolver but still validates DNSSEC itself.

`BASE_DIGEST` feeds the `org.opencontainers.image.base.digest` label; the
smoke test fails if it is missing or differs from the digest pinned in the
`FROM` lines.

## How it is built and verified

CI runs on every pull request and every push to `main`:

- **lint**: actionlint, zizmor, hadolint, shellcheck, the workflow policy
  test, the script tests and the Renovate config test.
- **privacy**: gitleaks over the full history, and the private-marker check
  over the tracked files, every commit message and author/committer identity,
  and every diff in the history. Pull requests from forks get no secrets, so
  this job is skipped for them.
- **build-test-scan**: build, label check, smoke test (including
  `unbound-checkconf`) and a Trivy scan that fails on fixable HIGH or CRITICAL
  findings.

All three jobs are required status checks for pull requests into `main`.
Publishing (`publish.yml`) does not repeat lint and privacy. It runs only for the current
HEAD of `main` (an older commit is refused) and repeats the build gates:
a build without cache, the label check, the smoke test and the Trivy scan.
Then it pushes the image by digest with an SBOM and SLSA provenance, checks
that the pushed layers and image config are the tested ones, signs the digest
with cosign (keyless, GitHub OIDC), adds a GitHub build provenance attestation,
and only then moves the tags.

A new image is published when:

- a Renovate pull request (new Unbound release, new Alpine base digest, tool
  and action updates) is merged to `main`;
- the weekly scheduled run rebuilds (Sunday 02:00 UTC), which picks up Alpine
  package fixes released since the last build;
- the daily scan (01:30 UTC) finds a fixable HIGH or CRITICAL vulnerability in
  `latest` and starts a publish run.

## Tags

| Tag | Meaning |
|-----|---------|
| `<unbound version>-<yyyymmddHHMM>` | Unique per publish (UTC build time), for example `1.2.3-202601020304`; the workflow never moves it, but the registry does not enforce that |
| `latest` | Moves to the newest publish |

Image: `ghcr.io/pieterwittebol/unbound-image`

## Verifying a signature

Images are signed in cosign's tag-based signature format. cosign 3.x needs
`--new-bundle-format=false` to find those signatures; cosign 2.x accepts the
flag too.

```sh
cosign verify \
  --new-bundle-format=false \
  --certificate-identity https://github.com/PieterWittebol/unbound-image/.github/workflows/publish.yml@refs/heads/main \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com \
  ghcr.io/pieterwittebol/unbound-image:latest
```

Provenance can be checked with:

```sh
gh attestation verify oci://ghcr.io/pieterwittebol/unbound-image:latest \
  --repo PieterWittebol/unbound-image \
  --signer-workflow PieterWittebol/unbound-image/.github/workflows/publish.yml
```

## Development

```sh
git config core.hooksPath .githooks
bash tests/test-private-markers.sh
bash tests/test-commit-msg-hook.sh
```

The pre-commit hook runs `scripts/check-private-markers.sh` on staged files
(patterns come from a local, untracked `.private-markers` file, or from the
`PRIVATE_MARKERS` environment variable in CI) and `gitleaks`. The commit-msg
hook runs the same check on the commit message and the author and committer
identity. CI also checks every commit message, identity and diff in the
history.

## Support

Maintained for personal use, without support or warranty. Issues and pull
requests may go unanswered.
