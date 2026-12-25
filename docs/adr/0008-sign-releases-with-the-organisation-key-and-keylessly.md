# 0008 — Sign releases with the organisation key and keylessly

- Status: proposed
- Date: 2026-12-23

## Context and problem statement

`crm` and `website` install the tarball of a GitHub release ([0005](0005-release-as-a-github-release-asset-not-npm.md)).
Its checksum proves that the bytes did not change, not who built them. The platform signs its images
with cosign, so the library needs a signature that a consumer can check in its own CI.

## Considered options

- Only the GitHub build-provenance attestation, checked with `gh attestation verify`.
- Only the organisation cosign key.
- Only a keyless cosign signature.
- The key signature and the keyless one, plus the provenance as a release asset.

## Decision outcome

All three. The key signature verifies offline and survives a Sigstore outage. The keyless signature
names the release workflow on `main` and is public in Rekor, so a stolen key alone is not enough.
The provenance names the source commit. The verifier needs all three, with the exact identity.

- The signer is `autorelease.yml` on `main`, not a reusable workflow: another repository could call
  a reusable one and get the same certificate identity.
- The key signature stays out of the transparency log. That keeps it verifiable without a network,
  and the keyless signature is the logged one.
- The key lives in the `publish` environment, limited to `main`, not in an organisation secret.
- The signing job runs no package code, and the job that runs package code holds no secret.
- A consumer trusts the public key that it committed, never the one in the release.
- A consumer's `bun.lock` must hold the sha512 of the signed tarball, which bun compares before it
  unpacks. That ties every install to the verified bytes without passing a file between jobs.

## Consequences

- A release without a signature cannot be published once the release workflow signs. When Sigstore
  is down, the release waits; it is never published unsigned.
- The tarball is signed before the release commit exists on `main`, so the provenance names the
  parent of the tagged commit. `check-release-commit.sh` allows only the version bump in between.
- A consumer needs bun 1.4.4 or newer; older versions ignore that hash, always or for cached files.
- Three statements in 0005 are outdated: `release-provenance.yml` compares the published asset and
  no longer replaces it, consumers record `sha256` digests, and the provenance does not name the
  tagged commit once the release workflow signs.
