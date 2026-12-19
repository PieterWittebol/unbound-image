# unbound-image

A minimal container image for the [Unbound](https://nlnetlabs.nl/projects/unbound/about/)
validating, recursive DNS resolver.

- Unbound is built from the official NLnet Labs release tarball. The build
  fails unless the tarball's GPG signature verifies against the NLnet Labs
  release signing key committed in this repository.
- Multi-stage build on a pinned Alpine base; the runtime image is built FROM
  scratch (no shell, no busybox, no apk) and holds only
  Unbound, its libraries and the DNSSEC root trust anchor.
- Runs as a non-root user, listens on port 5335 (TCP and UDP), amd64 only.

## Building locally

```bash
digest="$(sed -n 's/^FROM alpine[^@]*@\(sha256:[0-9a-f]*\).*/\1/p' Dockerfile | sort -u)"
docker build --build-arg BASE_DIGEST="$digest" -t unbound-image:test .
bash tests/smoke.sh unbound-image:test <unbound-version>
```

`BASE_DIGEST` feeds the `org.opencontainers.image.base.digest` label; the
smoke test fails if it is missing or differs from the digest pinned in the
`FROM` lines.

## How it is built and verified

Every pull request and push runs linting, a privacy and secret scan, a build,
a smoke test of the resulting image and a vulnerability scan. Publishing from
`main` repeats those gates, then pushes the image, signs it with cosign
(keyless, GitHub OIDC) and attaches an SBOM and SLSA provenance.

The image rebuilds on its own when a new Unbound release, a new base image or
a fixable vulnerability in the published image is found.

## Tags

| Tag | Meaning |
|-----|---------|
| `<unbound version>-<yyyymmddHHMM>` | Immutable, one per publish (UTC build time), for example `1.2.3-202601020304` |
| `latest` | Moves to the newest publish |

Image: `ghcr.io/pieterwittebol/unbound-image`

## Verifying a signature

```sh
cosign verify \
  --certificate-identity https://github.com/PieterWittebol/unbound-image/.github/workflows/publish.yml@refs/heads/main \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com \
  ghcr.io/pieterwittebol/unbound-image:latest
```

Provenance can be checked with:

```sh
gh attestation verify oci://ghcr.io/pieterwittebol/unbound-image:latest \
  --repo PieterWittebol/unbound-image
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
