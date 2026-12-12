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
  -> autorelease.yml, three jobs chained with needs:
     job build   (contents: write; App token; no id-token, no cosign secrets;
                  outputs: skipped, tag, version)
       changelog (git-push: false) -> make package -> make lint-licenses
       -> write-release-checksum.sh -> upload dist/, the release notes and a git bundle
          of the release commit and tag as workflow artifacts
     job sign    (needs: build; if: needs.build.outputs.skipped == 'false';
                  contents: read, id-token: write, attestations: write; the only job
                  that sees COSIGN_PRIVATE_KEY and COSIGN_PASSWORD; no App token)
       checkout github.sha -> download dist/
       -> make sign-release   (cosign keyless bundle + cosign key bundle)
       -> attest-build-provenance (subject: the tarball; bundle path output)
       -> make verify-release     (both bundles + provenance; fails closed)
       -> upload the four signature assets as a workflow artifact
     job publish (needs: [build, sign]; if: needs.build.outputs.skipped == 'false';
                  contents: write; its own App token; no id-token)
       checkout github.sha -> download dist/, signature assets and the git bundle
       -> release commit check (parent is github.sha; changes only package.json and
          CHANGELOG.md)
       -> make verify-release again (the tarball is re-checked before anything is pushed)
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

### 3.3 Files (new files are not at the repository root; several existing files are edited)

- `scripts/ci/release-signing-policy.sh`: identity, issuer, bundle name helpers.
- `scripts/ci/sign-release-tarball.sh <dist>`: signs both ways; fails closed (UT-FR-3).
- `scripts/ci/verify-release-signatures.sh <dist> [pubkey]`: UT-FR-7 verifier. Works on a
  local directory so it also runs against downloaded assets. With `VERIFY_DRY_RUN=1` it
  verifies the key bundle only against the given public key, prints which checks it skipped
  (keyless identity, provenance) and rejects the switch when `GITHUB_WORKFLOW_REF` names
  `autorelease.yml`; the release workflow never sets it. `sign-release-tarball.sh` applies the
  same guard to `SIGN_DRY_RUN`.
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
- `CONSUMING.md`, `CONTRIBUTING.md`, `README.md`: docs. The README Releases section still
  says the attestation names the tagged commit and gives the old verify command; both change
  with ADR-E20-3 and R-E20-7.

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
- Decision: build in one job, sign and attest in a separate job, verify, then push and create
  the release with all assets in one call from a third job. The workflow shape allows this
  because the changelog action does not push (`git-push: false`): the release commit and tag
  exist only locally in the build job and travel to the publish job as a git bundle artifact.
- Consequences: `autorelease.yml` becomes three jobs (`build`, `sign`, `publish`); only `sign`
  holds `id-token: write`, `attestations: write` and the cosign secrets, and only `build` and
  `publish` mint an App token (each its own; the action revokes a token when its job ends).
  `build` exposes the changelog step's `skipped` output, and `sign` and `publish` run only when
  it is `false`, which keeps today's "no release on a non-releasable push" guard. A signing
  failure leaves no tag because `publish` needs `sign`. The post-publication workflow becomes
  an independent re-verification.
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
  verifies without the attestations API. The re-pack comparison in `release-provenance.yml`
  stays as the reproducibility proof.
- What the attestation proves, precisely: the tarball with this digest was produced by the
  `autorelease.yml` run on the triggering commit of `main`. The tarball also contains the
  release commit's `package.json` version, which that commit changes, so the attested source
  commit is the parent of the tagged release commit, not the tag itself. That holds only if the
  changelog action does not pull a newer `main` first, so the release workflow sets
  `skip-git-pull: true` (T20.1.5) and `publish` asserts the parent before pushing. The binding is checked,
  not assumed: `release-provenance.yml` asserts that `git rev-parse <tag>^` equals the source
  digest recorded in the attestation and that the re-pack from the tag has the attested
  digest.
- Offline claim, narrowed: only the key bundle verifies with no network and no extra input
  (public key plus the bundle). `gh attestation verify --bundle` additionally needs a
  trusted-root file; a consumer that wants offline provenance generates one with
  `gh attestation trusted-root` on a connected machine, commits or carries it, and refreshes it
  when Sigstore rotates its root. This is documented as best effort in `CONSUMING.md`; the
  default consumer path verifies provenance online.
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

- Key secret missing or wrong password: `make sign-release` exits 1 in the `sign` job;
  `publish` never starts, so there is no tag and no release.
- Keyless token unavailable (`id-token` not granted): same.
- Signature check fails after signing or before the push: exit 1 before the push.
- Release creation fails after the tag push: the existing behaviour (daily asset check turns
  red); signing adds no new failure window because it runs before the push.
- Recovery before the tag push (key or secret missing, keyless token unavailable, a signature
  check that fails, the release commit check): nothing is published, so repair the cause and
  re-run the workflow or its failed jobs. The release version is computed again from the same
  untagged history, so a re-run cuts the same version.
- Recovery after the tag push (the tag exists, `gh release create` failed): do not re-run the
  whole workflow. The version preflight (`check-release-version.sh`) sees the existing tag, and
  the changelog step would also compute the next version. Re-run only the failed `publish` job,
  which reuses the `build` and `sign` artifacts of the same run and the same `github.sha`. That
  is safe only while `main` still holds the release commit, the tag points at it, and no release
  exists for the tag: the commit and tag pushes then change nothing, `make verify-release`
  re-checks the tarball, and `gh release create` runs once. If `main` moved on but no release
  exists for the tag, do not re-run; a maintainer creates the release by hand with the six
  verified assets in the same single `gh release create` call, after deleting any draft release
  a failed upload left for the tag (drafts are not immutable). If a published release already
  exists for the tag, it is immutable and cannot take more assets (`gh release upload` fails),
  so cut a new version.
- Immutable release with a bad signature already published (found only after publication):
  cut a new version; do not edit.
- Non-releasable push (`skipped` is not `false`): `build` packs nothing and `sign` and
  `publish` are skipped, as today.
- Rekor outage: keyless signing fails, so the release fails; a re-run after the outage is safe
  because no tag was pushed.

## 6. Security and permissions

- `permissions: {}` at workflow top level stays. Per job: `build` has `contents: write`
  (App token for the checkout); `sign` has `contents: read`, `id-token: write` and
  `attestations: write`; `publish` has `contents: write`. The post-release workflow loses its
  attest step (ADR-E20-3), so it drops `id-token: write` and `attestations: write` and keeps
  `contents: read` only.
- The keyless identity is the workflow file, so any step of any job in it could in principle
  request an OIDC token if the job had `id-token: write`. Only `sign` has it, and `sign` runs
  no third-party code except SHA-pinned installer and attest actions; the third-party
  changelog action runs in `build`, which has no `id-token`. It can still influence what
  `sign` signs, because it runs before packaging; that residual is R-E20-9.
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
  `autorelease_push_ordering.bats` first; the push step lives only in `publish`, `publish`
  needs `build` and `sign`, and the release-commit check and `make verify-release` precede the
  push inside `publish`.
- R-E20-7: the provenance attestation produced before the release commit records the
  triggering commit on `main`, not the later `chore(release)` tag commit, although the tarball
  contains that commit's `package.json`. Consumers therefore verify `--source-ref
refs/heads/main` and the workflow identity, not the tag ref. The binding between the two is
  checked in `release-provenance.yml` (tag parent equals the attested source digest; re-pack
  from the tag has the attested digest), see ADR-E20-3. Recorded so nobody "fixes" the check by
  pinning the tag ref.
- R-E20-8: keyless signing cannot run in the pull-request dry run (no Rekor, no OIDC for forks).
  The dry run covers the key path and the verifier's negative cases; the keyless path is first
  proven by the real release, and the post-release workflow re-verifies it. A failed keyless
  step still stops the release before the tag (section 5).
- R-E20-9 (residual risk, reduced, not resolved): the third-party
  `TriPSs/conventional-changelog-action` runs in `build` before `make package`, with the App
  token, and can change the working tree that is packed. `sign` signs and attests whatever
  `build` uploaded, so a compromised action could get a tampered tarball signed.
  What the job split removes: the action can no longer mint a keyless signature or attestation
  itself (no `id-token` in `build`) and never sees the cosign key (secrets only in `sign`).
  What mitigates the rest, and what does not:
  - The action is pinned to a full commit SHA (`469f0e5`, v6.5.0) and moves only through a
    reviewed Dependabot PR, so a compromise of its tags does not reach the release.
  - Prevention for committed changes: `publish` refuses a release commit whose parent is not
    `github.sha` or that changes any file other than `package.json` and `CHANGELOG.md`
    (T20.1.5), so the action cannot add source changes to the tagged tree unnoticed.
  - Detection for uncommitted changes: `release-provenance.yml` re-packs from the tag and
    compares its digest with the published asset and the attested subject (ADR-E20-3,
    T20.1.6). A tarball packed from a modified working tree fails that check, but only after
    publication; the release is then superseded by the next version (section 5).
  - Not a mitigation: `sign` and `publish` re-checking the tarball against the `.sha256`
    sidecar, because `build` writes the sidecar from the same `dist/`; a tampered tarball comes
    with a matching sidecar. `make verify-release` proves the signatures, not the build.
    Removing the residual would mean packing in a job that runs no third-party code (for example
    re-packing in `sign` from the release commit and comparing digests before signing); that
    costs a second `make start-bun` and `make package` and is left as a follow-up decision.
    Separately, a compromised SHA-pinned installer or attest action inside `sign` could still
    sign; that is the trust every keyless release extends to its signing steps, and the key
    signature adds a second, independent identity.
