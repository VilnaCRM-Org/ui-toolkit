---
stepsCompleted: [1, 2]
status: 'complete'
epic: 'E20'
issue: 'VilnaCRM-Org/ui-toolkit#211'
inputDocuments:
  - 'specs/211-signed-releases/research.md'
---

# Product Brief - Signed ui-toolkit releases and automated consumer bumps

Predecessor: [research.md](research.md). Successor: [prd.md](prd.md).

## Problem

`@vilnacrm/ui-toolkit` reaches `website` and `crm` as a release tarball downloaded from a
GitHub release URL. Today a consumer can check three things: the release API's digest, the
`.sha256` sidecar and a GitHub provenance attestation created after publication. None of them
can be verified offline, none uses the org signing identity that the Kubernetes-native
platform adopts for every other artifact (cosign keyless and cosign key, ADR-25), and the
consumer pin is advanced by hand: `website` is still on v0.5.0 while v0.8.0 exists.

## Goal

One release path in which the tarball ships with: a cosign keyless signature bundle, a cosign
key signature bundle, a provenance attestation bundle and the public key, all attached at
release creation; consumers verify before use; and bump pull requests for `website` and `crm`
appear on every release. ui-toolkit stays a library: no chart, no discovery, Storybook on
GitHub Pages.

## Users

- Release manager (maintainer of ui-toolkit): wants a release that cannot be published unsigned.
- Service developer in `website` or `crm`: wants an install that fails on a tampered or
  unsigned tarball and a ready bump PR to review.
- Platform maintainer (bootstrap-infrastructure): wants proof that ui-toolkit is never deployed
  or discovered, so the platform has one rule for libraries.
- Air-gapped client: wants to verify with a public key and no network access to Rekor.

## Scope

In scope (this repository):

- S20.1: sign, attest and publish the signature assets; verification script and workflow
  gates; key-secret setup instructions (human-only step).
- S20.2 (ui-toolkit side): the consumer verification contract, the verifier script and the
  negative fixtures; the `website` and `crm` work is a hand-off to those repositories.
- S20.3: a shareable Renovate preset and its offline validation; consumer adoption and the
  dry run are recorded in the consumers.
- S20.4: a fixture-tested "not deployable, not discovered" check.

Out of scope: any change to component code, the public API or the exports; publishing to a
registry; signing Storybook; an SBOM attestation (the `sbom` workflow keeps publishing
CycloneDX documents as build artifacts); cluster admission policy (no ui-toolkit artifact
runs in a cluster); production code changes in this planning PR.

## Success measures

- A published release lists six assets: tarball, `.sha256`, keyless bundle, key bundle,
  provenance bundle and `cosign.pub`; the tarball is the only payload.
- `cosign verify-blob` passes with the pinned identity and with the committed public key; it
  fails for an unsigned, tampered or foreign-signed tarball (fixtures).
- A release run without the cosign key secret fails before any tag is pushed.
- Within one release cycle both consumers receive a bump PR; a failing consumer build blocks it.
- `make lint-not-deployable` fails when a chart path or a platform workflow call appears.

> Assumption: the six assets are `vilnacrm-ui-toolkit-<v>.tgz`, its `.sha256`, the keyless
> bundle (`.keyless.sigstore.json`), the key bundle (`.key.sigstore.json`), the provenance bundle
> (`.provenance.sigstore.json`) and `cosign.pub` (architecture.md section 3.1). `cosign.pub` may
> be dropped if the org publishes the key elsewhere.

## Risks (summary; detail in architecture.md)

- Key custody and secret visibility are human steps (S6.2, NFR-17) and can block S20.1.
- Immutable releases: a signing mistake found after publication cannot be repaired by editing
  assets; the next version must be cut. A signing failure before publication stops the run
  before any tag is pushed and is fixed by repairing the key and re-running.
- A bump PR can never be fully automatic while consumers keep a committed digests file.
- `website` is three minor versions behind (v0.5.0 against v0.8.0); its first
  signed bump may carry API changes.
