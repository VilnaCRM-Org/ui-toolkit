---
stepsCompleted: [1, 2, 3, 4]
status: 'complete'
epic: 'E20'
issue: 'VilnaCRM-Org/ui-toolkit#211'
inputDocuments:
  - 'specs/211-signed-releases/prd.md'
  - 'architecture.md of specs/issue-307-k8s-native-platform in bootstrap-infrastructure#311'
---

# Architecture - Signed releases and consumer bumps (E20)

Predecessors: [research.md](research.md), [brief.md](brief.md), [prd.md](prd.md).
Successor: [epics-stories.md](epics-stories.md).

## 1. Scope of the architecture

Only the release, verification, bump and "not deployable" surface of ui-toolkit. The
platform items of the org architecture (chart from library `vilna-service`, Rollout, probes,
`/metrics`, Kafka, PostgreSQL 19 through CNPG and PgBouncer, multi-arch image, `deploy/prod`
promotion, Tilt fragment) are all **not applicable**: ui-toolkit is a library with no runtime.
Section 7 records that decision per item so a reader does not look for them.

## 2. Current state

```bash
push to main
  -> autorelease.yml (contents: write)
       changelog -> make package -> make lint-licenses
       -> push release commit -> push tag -> gh release create
            assets: vilnacrm-ui-toolkit-<v>.tgz, <tgz>.sha256
release published
  -> release-provenance.yml (id-token, attestations: write)
       re-pack from tag -> make lint-licenses -> attest-build-provenance (re-pack)
       -> verify-release-asset.sh (release digest and .sha256 equal the re-pack)
daily -> release-asset-check.yml (newest tag has a release with the tarball)
consumer (website, crm) -> package.json URL pin + bun.lock + config/ui-toolkit-checksums.json
```

## 3. Target state

```bash
push to main
  -> autorelease.yml (contents: write; signing job scope: id-token: write, attestations: write)
       changelog -> make package -> make lint-licenses -> write-release-checksum.sh
       -> make sign-release        (cosign keyless bundle + cosign key bundle)
       -> attest-build-provenance  (subject: the uploaded tarball; bundle path output)
       -> make verify-release      (both bundles + provenance, self-check; fails closed)
       -> push release commit -> push tag
       -> gh release create  (tgz, .sha256, keyless bundle, key bundle,
                              provenance bundle, cosign.pub)  -- one call, immutable
release published
  -> release-provenance.yml
       re-pack digest check (unchanged) + download published assets
       -> make verify-release on the downloaded assets
daily -> release-asset-check.yml (all six assets present on the newest signed release)
consumers
  -> Renovate (preset from this repo) opens one bump PR per release
  -> consumer CI: verify signature, then lint-ui-toolkit digests, build, tests
```

### 3.1 Release assets (UT-FR-5)

- `vilnacrm-ui-toolkit-<v>.tgz`: the tarball.
- `vilnacrm-ui-toolkit-<v>.tgz.sha256`: sidecar (exists today).
- `vilnacrm-ui-toolkit-<v>.tgz.keyless.sigstore.json`: cosign keyless bundle (signature,
  Fulcio certificate chain, Rekor inclusion proof).
- `vilnacrm-ui-toolkit-<v>.tgz.key.sigstore.json`: cosign key bundle.
- `vilnacrm-ui-toolkit-<v>.tgz.provenance.sigstore.json`: the build provenance attestation.
- `cosign.pub`: the org public key (committed as `config/cosign.pub`), for convenience. The
  trust anchor for a consumer is the copy it commits, never this asset (a tampered release
  could swap it).

### 3.2 Identities

- Keyless certificate identity:
  `https://github.com/VilnaCRM-Org/ui-toolkit/.github/workflows/autorelease.yml@refs/heads/main`.
  Issuer: `https://token.actions.githubusercontent.com`. The trigger is `push` on `main`.
  The strings live in one script (`scripts/ci/release-signing-policy.sh`) that the signer,
  the verifier and the docs test all read, so they cannot drift apart.
- Key identity: the org cosign key pair of S6.2 (Q-E20-2). Secrets `COSIGN_PRIVATE_KEY` and
  `COSIGN_PASSWORD`, supplied to the signing step as `env://` values only.
- The identity is the release workflow, not a reusable `service-publish.yml`: ui-toolkit is
  outside the platform's `ClusterImagePolicy` (FR-36 covers deployable repositories only).

### 3.3 Files (all additive; none at the repository root)

- `scripts/ci/release-signing-policy.sh`: identity, issuer, bundle name helpers.
- `scripts/ci/sign-release-tarball.sh <dist>`: signs both ways; fails closed (UT-FR-3).
- `scripts/ci/verify-release-signatures.sh <dist> [pubkey]`: UT-FR-7 verifier. Works on a
  local directory so it also runs against downloaded assets.
- `scripts/ci/check-not-deployable.sh [root]`: UT-FR-19 check.
- `.github/renovate/ui-toolkit-consumer.json`: the shareable preset (UT-FR-15, UT-FR-16).
- `Makefile`: targets `sign-release`, `verify-release`, `lint-not-deployable`,
  `lint-renovate-preset`; `lint-not-deployable` and `lint-renovate-preset` join `lint`.
- `.github/workflows/autorelease.yml`, `release-provenance.yml`, `release-asset-check.yml`,
  `release-dry-run.yml`: edited (SHA-pinned actions only).
- `tests/bats/release_signing.bats`, `tests/bats/not_deployable.bats`,
  `tests/bats/renovate_preset.bats`, plus edits to `release_provenance.bats`,
  `autorelease_push_ordering.bats`, `consumer_docs_contract.bats`,
  `make-target-coverage.tsv`; fixtures under `tests/bats/fixtures/release-signing/`.
- `CONSUMING.md`, `CONTRIBUTING.md`: docs.

> Assumption: scripts stay in bash with `jq` (already present in CI images; used by
> `verify-release-asset.sh`), matching the existing release scripts. TypeScript with 100%
> coverage and mutation testing would add cost for glue code the Bats suite covers well.
> Org NFR-29 asks for Python helpers instead of new bash helpers, but that clause is scoped to
> bootstrap-infrastructure; this repository has no Python toolchain and its release scripts are
> bash, so the repository rule wins (accepted deviation, readiness review).

## 4. Decisions (ADRs)

### ADR-E20-1 Sign in `autorelease.yml`, before the release exists

- Status: Accepted.
- Context: releases are immutable; `release-provenance.yml` runs after publication and
  cannot attach assets. The org requires the release to "verify when published".
- Decision: sign and attest in the release job, verify, then push and create the release
  with all assets in one call.
- Consequences: `autorelease.yml` gains `id-token: write` and `attestations: write`
  (job-scoped); a signing failure leaves no tag. The post-publication workflow becomes an
  independent re-verification.
- Rejected: signing in `release-provenance.yml` (assets cannot be added); a separate
  post-release signing workflow that uploads (breaks immutability).

### ADR-E20-2 Dual signature (keyless and key), key mandatory

- Status: Accepted (inherits org ADR-25).
- Context: air-gapped clients cannot reach Rekor or the sigstore TUF root.
- Decision: both signatures every release; missing key is a hard failure.
- Consequences: two verification paths, both tested; key custody is a human gate.
- Rejected: keyless only; key only (loses the transparency log).

### ADR-E20-3 Provenance stays GitHub-native, produced in the release job

- Status: Accepted.
- Decision: keep `actions/attest-build-provenance` (already pinned and in use), move its
  subject from the re-pack to the uploaded tarball, and publish its bundle as an asset so it
  verifies offline (`cosign verify-blob-attestation` or `gh attestation verify --bundle`).
  The re-pack comparison in `release-provenance.yml` stays as the reproducibility proof.
- Rejected: a hand-built SLSA predicate (needless code); dropping the re-pack check.

### ADR-E20-4 Renovate with a shared preset; digests refreshed by a consumer step

- Status: Proposed, confirmed by spike T20.3.1 (Q-E20-1).
- Context: Dependabot cannot bump a release-URL dependency. The bump changes three things:
  the URL in `package.json`, `bun.lock` and `config/ui-toolkit-checksums.json`.
- Decision: a `customManagers` regex manager (datasource `github-release-attachments`,
  depName `VilnaCRM-Org/ui-toolkit`) in a preset published from this repository; consumers
  `extends` it. Renovate edits the URL; the consumer's existing `make update-ui-toolkit`
  refreshes the digests in a `postUpgradeTasks` command when the org Renovate is self-hosted,
  otherwise a consumer workflow does it on the Renovate branch after the signature check.
- Consequences: a hosted-only Renovate yields a first CI run that is red on
  `lint-ui-toolkit` until the refresh commit lands; that is acceptable and documented.
- Rejected: a push-based workflow in ui-toolkit that opens PRs in consumers (needs a
  cross-repository write token, which widens the release App's blast radius); manual bumps.
- Fallback: that push-based workflow, with a narrowly scoped token, if the org declines Renovate.

### ADR-E20-5 "Not deployable" as a check of absence plus a Pages assertion

- Status: Accepted.
- Decision: `check-not-deployable.sh` fails on: any `deploy/` directory, `Chart.yaml`,
  `release.yaml`, `values-*.yaml` under a chart path, a workflow that calls
  `service-publish.yml` or `service-ci.yml`, an image push to
  `ghcr.io/vilnacrm-org/ui-toolkit`, or a `storybook-deploy.yml` without `actions/deploy-pages`.
  A Bats fixture copies the tree, adds each forbidden item in turn and expects a failure.
- Consequences: cheap, hermetic, runs in `make lint`. The ApplicationSet side (S8.1) is a
  separate negative fixture in bootstrap-infrastructure.

### ADR-E20-6 Consumers trust a committed public key, not the release asset

- Status: Accepted.
- Decision: `website` and `crm` commit `config/ui-toolkit-cosign.pub` (copied once from the org
  key location of S6.2) and the expected keyless identity; their verifier ignores the release's
  `cosign.pub`. Rotation is a reviewed commit in each consumer.

## 5. Failure modes and ordering contract

- Key secret missing or wrong password: `make sign-release` exits 1; no tag, no release.
- Keyless token unavailable (`id-token` not granted): same.
- Signature check fails after signing: exit 1 before the push.
- Release creation fails after the tag push: the existing behaviour (daily asset check turns
  red); signing adds no new failure window because it runs before the push.
- Immutable release with a bad signature already published: cut a new version; do not edit.
- Rekor outage: keyless signing fails, so the release fails; a re-run after the outage is safe
  because no tag was pushed.

## 6. Security and permissions

- `permissions: {}` at workflow top level stays. The signing job adds only `id-token: write`
  and `attestations: write` beside `contents: write`. The post-release workflow loses its
  attest step (ADR-E20-3), so it drops `id-token: write` and `attestations: write` and keeps
  `contents: read` only.
- `autorelease.yml` has one job, so `id-token: write` is visible to every step in it, including
  the third-party changelog action (R-E20-9).
- The private key is read through `env://COSIGN_PRIVATE_KEY`; it is not written to the
  workspace, and `make lint-secrets` still scans the tree. Org secret visibility for the repo
  is an admin step (same pattern as `VILNACRM_APP_ID`, issue #162 notes).
- The consumer-side verifier pins the issuer and the exact identity string; a regexp match is
  not used.

## 7. Platform items that do not apply (decided, not forgotten)

- Chart from `vilna-service`, Rollout, probes, `/metrics`, `deploy/prod` promotion, Tilt
  fragment: ui-toolkit has no runtime (strategy section 5, FR-62).
- Kafka instead of SQS, PostgreSQL 19 via CNPG and PgBouncer: no messaging, no database.
- Multi-arch image: the artifact is a JavaScript tarball, architecture independent. The CI
  images (`Dockerfile`, `Dockerfile.playwright`, `Dockerfile.rca`) are build tooling, not
  shipped, and are out of E24 here (E24 owns service images).
- cosign for the image: there is no shipped image; the signed subject is the tarball.
- Discovery: no topic and no chart path (S20.4).

## 8. Risks

- R-E20-1: key custody delays S20.1 (human-only, depends on S6.2). Mitigation: develop and
  test with a throwaway key pair in the dry run; the real key is the last, human, step.
- R-E20-2: bumping `website` from v0.5.0 across several releases. Mitigation: the consumer PR
  that adds the verify gate also moves the pin to the first signed release (the gate cannot
  pass on an unsigned pin); Renovate PRs follow; review notes list changed peers.
- R-E20-3: a consumer build that breaks on a bump (peer or API change). `crm` is already on
  React 19 and MUI 9, so no peer blocker is known today. Mitigation: required checks and no
  automerge keep a red bump PR open; the rule never forces it.
- R-E20-4: cosign bundle format differs between 2.x and 3.x. Mitigation: spike T20.1.1 pins
  the version and records the format in the verifier test fixtures.
- R-E20-5: Renovate not approved by the org. Mitigation: ADR-E20-4 fallback.
- R-E20-6: workflow edit weakens the push-ordering contract. Mitigation: extend
  `autorelease_push_ordering.bats` first; sign and verify must precede the push.
- R-E20-7: the provenance attestation produced before the release commit records the
  triggering commit on `main`, not the later `chore(release)` tag commit. Consumers therefore
  verify `--source-ref refs/heads/main` and the workflow identity, not the tag ref. The
  `release provenance` re-pack from the tag stays as the proof that the tag source produces the
  same bytes. Recorded so nobody "fixes" the check by pinning the tag ref.
- R-E20-8: keyless signing cannot run in the pull-request dry run (no Rekor, no OIDC for forks).
  The dry run covers the key path and the verifier's negative cases; the keyless path is first
  proven by the real release, and the post-release workflow re-verifies it. A failed keyless
  step still stops the release before the tag (section 5).
- R-E20-9: the OIDC token permission is job-wide and the release job also runs
  `TriPSs/conventional-changelog-action`. Mitigation: the action stays SHA-pinned; splitting
  signing into a second job (tarball passed as an artifact) is a valid hardening the
  implementer may choose if it keeps the push-ordering contract.
