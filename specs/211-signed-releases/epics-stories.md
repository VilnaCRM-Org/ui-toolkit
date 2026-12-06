---
stepsCompleted: [1, 2, 3]
status: 'complete'
epic: 'E20'
issue: 'VilnaCRM-Org/ui-toolkit#211'
inputDocuments:
  - 'specs/211-signed-releases/prd.md'
  - 'specs/211-signed-releases/architecture.md'
---

# Epics and Stories - E20 Sign ui-toolkit releases and automate consumer bumps

Predecessors: [prd.md](prd.md), [architecture.md](architecture.md).
Successor: [readiness.md](readiness.md).

Org epic E20 in `specs/issue-307-k8s-native-platform/epics.md` in
VilnaCRM-Org/bootstrap-infrastructure#311:
owning repository `ui-toolkit`, contributing `crm` and `website`, phase P4, depends on E6 and
E8, 4 stories, 8 planned engineer-days. This file keeps the org story IDs and expands each
into repository tasks (`T<story>.<n>`). No story touches components, so there is no
component-first split; stories are marked independent or dependent for parallel dispatch.

Common rules for every task: commit form `<type>(#211): <subject>`; run through `make`; no
threshold lowered; no protected config edited; every new `uses:` pinned by SHA with a
`# v<semver>` comment; Bats tests for every shell script (positive, negative, edge).

## Dependency graph

```bash
S6.2 (org key, human) --> T20.1.9 (secrets, config/cosign.pub) --> S20.1 merge
S20.1 --> S20.2 (consumers: verify gate + manual pin to first signed release)
S20.1 --> S20.3 (needs a signed release; consumer PRs after S20.2 lands)
S8.1 (ApplicationSet) -----> S20.4 (independent for the repo check; fixture half after S8.1)
```

## Story S20.1 Signed release tarball with provenance

- Repository: ui-toolkit. Phase P4. Size 3 days. Human-only: no, except T20.1.9.
- Marked: dependent on S6.2 for the real key (develop independently with a throwaway key).
- Merge gate: the PR that edits `autorelease.yml` merges only after T20.1.9 has installed the
  two secrets and committed the public key; merged earlier, every release on `main` fails closed
  (UT-FR-3).
- Traces: FR-62 (UT-FR-1 to UT-FR-11, UT-FR-22, UT-FR-23; UT-NFR-1 to UT-NFR-5,
  UT-NFR-7 to UT-NFR-10).

As a release manager, I want ui-toolkit releases that publish a cosign-signed tarball with
provenance, so that consumers can verify what they install.

### Acceptance criteria S20.1

- Given a release, when published, then the tarball verifies: `make verify-release` exits 0 on
  the published assets with the pinned identity and with the committed public key.
- Given an unsigned tarball, when the consumer check runs, then it fails with a message that
  names the missing bundle.
- Given the key secrets missing, when the release job runs, then it fails before the release
  commit and tag are pushed.
- Verification: cosign verify in CI (`release provenance` workflow and the dry run).

### Tasks S20.1

- T20.1.1 Spike, 0.5 day: choose and pin the cosign version and installer action SHA (at least
  14 days old); record the bundle format (`--bundle`, `--new-bundle-format` as needed), the
  `verify-blob` flags for both paths and for the attestation bundle. Output: a note appended to
  `architecture.md` section 3.2 and the pinned values in `scripts/ci/release-signing-policy.sh`.
- T20.1.2 Add `scripts/ci/release-signing-policy.sh` (identity, issuer, bundle-name functions)
  and `scripts/ci/sign-release-tarball.sh <dist>`: exactly one tarball in `dist/` (reuse the
  rule of `write-release-checksum.sh`), keyless `sign-blob` to `<tgz>.keyless.sigstore.json`,
  key `sign-blob` with `--key env://COSIGN_PRIVATE_KEY` to `<tgz>.key.sigstore.json`; exit 1 on
  an empty `COSIGN_PRIVATE_KEY` or `COSIGN_PASSWORD` before any signing; never print a secret.
- T20.1.3 Add `scripts/ci/verify-release-signatures.sh <dist> [pubkey]`: for the tarball,
  verify keyless (exact identity and issuer, no regexp), key (public key argument, default
  `cosign.pub` in the directory only for the local self-check), and the provenance bundle;
  distinct non-zero messages for: tarball missing, bundle missing, signature invalid,
  identity mismatch, key mismatch. Parse any JSON with `jq`, not `grep`.
- T20.1.4 Makefile targets `sign-release` and `verify-release` (run in the `bun` container only
  where the existing `package` flow needs it; cosign itself runs on the runner). Add rows to
  `tests/bats/make-target-coverage.tsv` and keep `doc_make_target_coverage.bats` green by
  documenting them in `CONTRIBUTING.md`.
- T20.1.5 Edit `.github/workflows/autorelease.yml`: add the cosign installer step (SHA pinned),
  job permissions `id-token: write` and `attestations: write`, then steps in this order:
  checksum, `make sign-release`, `actions/attest-build-provenance` on `dist/*.tgz` (bundle path
  captured), copy the provenance bundle to its asset name, `make verify-release`, push commit,
  push tag, `gh release create` with all six assets in one call. Keep the existing App-token
  and GH006 handling untouched.
- T20.1.6 Edit `.github/workflows/release-provenance.yml`: keep the re-pack and digest steps,
  add a step that downloads the published assets with `gh release download` and runs
  `make verify-release`; skip it with a notice for tags earlier than the first signed version
  (constant in `release-signing-policy.sh`). Remove its `attest-build-provenance` step (moved
  to the release job by ADR-E20-3) and drop its `id-token` and `attestations` permissions to
  `contents: read`. Edit `release-asset-check.yml` to assert the six assets for signed versions.
- T20.1.7 Edit `.github/workflows/release-dry-run.yml`: generate a throwaway cosign key pair in
  the job, run `make sign-release` with it in key-only dry mode (a `SIGN_DRY_RUN=1` switch skips
  keyless, which needs OIDC and Rekor), run `make verify-release`, then prove the negative cases
  on copies (unsigned, tampered, wrong key). The dry run never uses org secrets.
- T20.1.8 Tests: `tests/bats/release_signing.bats` with a stubbed `cosign` (positive, key
  missing, password missing, two tarballs, zero tarballs, tampered tarball, wrong identity, wrong
  key, missing bundle, secret never in output); extend `release_provenance.bats` and
  `autorelease_push_ordering.bats` (sign and verify precede the push; one `gh release create`
  with six assets; no `--clobber` or `gh release upload`). Invert the existing
  `release_provenance.bats` tests that assert the release workflow has no
  `attest-build-provenance` step and that `release-provenance.yml` holds `id-token` and
  `attestations` permissions. Extend `release_dry_run.bats` so the dry run keeps the release's
  step order with sign and verify, and assert that `autorelease.yml` never sets
  `SIGN_DRY_RUN` (the key-only switch must not reach a real release). Fixtures under
  `tests/bats/fixtures/release-signing/`.
- T20.1.9 Human-only (NFR-17): the org owner obtains the S6.2 key pair, stores
  `COSIGN_PRIVATE_KEY` and `COSIGN_PASSWORD` as organisation secrets visible to this
  repository, commits the public key as `config/cosign.pub` (the file the release uploads as
  `cosign.pub`; `config/` is already copied by the `Dockerfile`) through a reviewed change, and
  records rotation steps in
  `CONTRIBUTING.md`. An agent never creates or reads the private key. The task ends with the
  first signed release (a normal conventional-commit merge to `main`).
- T20.1.10 Docs: `CONSUMING.md` "Wiring the dependency" and verification sections, and
  `CONTRIBUTING.md` release and supply-chain sections; update `consumer_docs_contract.bats`.

### Definition of done

`make ci` green (lint, build, unit, integration, Bats); `make verify-release` green on a real
signed release; `release provenance` green on that release; the daily asset check green.

## Story S20.2 Consumer verification step

- Repository: website (and crm). ui-toolkit provides the contract. Phase P4. Size 2 days.
- Marked: dependent on S20.1 (a signed release must exist).
- Traces: FR-62 (UT-FR-12 to UT-FR-14).

As a service developer, I want website and crm verifying the signature before use, so that the
chain is checked end to end.

### Acceptance criteria S20.2

- Given a signed release, when consumers install, then verification passes.
- Given a tampered tarball, when consumers install, then it fails.
- Verification: CI in website and crm.

### Tasks in this repository S20.2

- T20.2.1 Publish the contract in `CONSUMING.md`: the exact commands (download the six assets,
  `cosign verify-blob` for both paths, attestation check, digest compare), the identity and
  issuer strings, the "commit the public key" rule (ADR-E20-6) and the expected error text.
  Correct the stale `CONSUMING.md` sentence that calls `crm` "React 18.3 and MUI 7" (crm is on
  React 19 and MUI 9).
- T20.2.2 Keep `verify-release-signatures.sh` dependency-light (bash, cosign, jq, sha256sum) so
  consumers can vendor it by copying; add a header comment with the source commit rule
  "copy, review, commit; never fetch at install time".
- T20.2.3 Export the fixtures (valid, unsigned, tampered, wrong identity, wrong key) under
  `tests/bats/fixtures/release-signing/` with a README line explaining that consumers may copy
  them; a Bats test runs the documented `CONSUMING.md` snippet against them.

### Hand-off tasks (executed in the consumer repositories, tracked in their own epics)

- website: `make verify-ui-toolkit-signature`, wired into `lint-ui-toolkit` and CI; committed
  `config/ui-toolkit-cosign.pub`; negative CI case with a tampered fixture.
- crm: the same, using its `scripts/ci/` layout and issue #250 digest file. crm is already on
  React 19 and MUI 9 and on v0.8.0, so no peer blocker applies.
- Ordering in both consumers: v0.5.0 and v0.8.0 are unsigned, so the PR that adds the enforcing
  verify step also moves the pin to the first signed release (a manual bump with refreshed
  digests). Renovate bump PRs (S20.3) start after that PR merges.

## Story S20.3 Automated bump rule

- Repository: ui-toolkit (preset), consumers (adoption). Phase P4. Size 2 days.
- Marked: dependent on S20.1 (there must be a signed release to bump to).
- Traces: FR-62 (UT-FR-15 to UT-FR-18).

As a release manager, I want bump pull requests for website and crm, so that consumers stay
current.

### Acceptance criteria S20.3

- Given a new release, when the rule runs, then both consumers get a PR.
- Given a failing consumer build, when a bump PR opens, then it is not merged.
- Given a prerelease or a version older than the first signed one, when the rule runs, then no
  PR opens.
- Given a consumer already on the newest release, when the rule runs, then no PR opens.
- Given an edited preset with `automerge` true, when `make lint-renovate-preset` runs, then it
  fails.
- Verification: Renovate dry run.

### Tasks S20.3

- T20.3.1 Spike, 0.5 day: confirm the org Renovate flavour (Q-E20-1), that the
  `github-release-attachments` datasource resolves `VilnaCRM-Org/ui-toolkit`, and that a regex
  manager rewrites the release URL in `package.json`. Choose between `postUpgradeTasks` and the
  consumer refresh workflow (ADR-E20-4).
- T20.3.2 Add `.github/renovate/ui-toolkit-consumer.json`: regex manager for
  `vilnacrm-ui-toolkit-<version>.tgz`, stable releases only, `automerge: false`, one PR per
  release, labels `dependencies` and `ui-toolkit`, commit message
  `chore(deps): bump @vilnacrm/ui-toolkit to <v>` (consumer commit conventions confirmed in
  the spike). The 14-day minimum release age of
  NFR-28 is not applied to this first-party package.
- T20.3.3 Makefile target `lint-renovate-preset` running `renovate-config-validator` from a
  digest-pinned image (new `RENOVATE_IMAGE` variable beside `GITLEAKS_IMAGE`); add it to `lint`,
  or, if the image makes `make lint` slow or needs network, follow the host-only `lint-secrets`
  pattern with its own workflow job and record the choice;
  `tests/bats/renovate_preset.bats` asserts `automerge` is false, prereleases are excluded
  and the preset names no secret.
- T20.3.4 Consumer adoption hand-off: `renovate.json` in website and crm with
  `extends: ["github>VilnaCRM-Org/ui-toolkit//.github/renovate/ui-toolkit-consumer"]`, and the
  digest refresh step per T20.3.1. Required checks (including the signature verify) stay on the
  consumer rulesets, which is what keeps a failing bump PR from merging.
- T20.3.5 Dry run: run Renovate with `--dry-run=full` against each consumer and record the
  would-be PRs in `run-summary.md` of the implementation PR; second dry run with the toolkit
  version already current proves "no PR when nothing changed".

## Story S20.4 Not deployable, not discovered

- Repository: ui-toolkit. Phase P4. Size 1 day.
- Marked: independent for the repository check; the ApplicationSet negative fixture is
  dependent on S8.1 (owned by bootstrap-infrastructure).
- Traces: FR-62, FR-44 (UT-FR-19 to UT-FR-21).

As a platform maintainer, I want a check that ui-toolkit has no chart or discovery topic and
that Storybook stays on GitHub Pages, so that it is never deployed by the platform.

### Acceptance criteria S20.4

- Given the ApplicationSet, when it scans, then ui-toolkit is not discovered (fixture in S8.1).
- Given a chart path added, when CI runs, then it fails.
- Verification: fixture test.

### Tasks S20.4

- T20.4.1 `scripts/ci/check-not-deployable.sh [root]` per ADR-E20-5, with one clear message per
  forbidden item.
- T20.4.2 Makefile target `lint-not-deployable`, added to `lint`; row in
  `tests/bats/make-target-coverage.tsv`; documented in `CONTRIBUTING.md`.
- T20.4.3 `tests/bats/not_deployable.bats`: passes on the real tree; for each forbidden item
  (an empty `deploy/` directory, `deploy/chart/Chart.yaml`, `deploy/chart/release.yaml`,
  `deploy/chart/values-test.yaml`, a workflow calling `service-publish.yml`, a workflow calling
  `service-ci.yml`, a `ghcr.io/vilnacrm-org/ui-toolkit` push, a Storybook deploy without
  `actions/deploy-pages`) copies the tree to a temp dir, adds it and expects a non-zero exit
  with the matching message; edge: `deploy` as a file name inside `src/` text is not a hit.
- T20.4.4 Cross-repo note in `CONTRIBUTING.md`: the platform lists ui-toolkit as a negative
  fixture in S8.1; link the org story, not a blob URL.

## FR coverage map

- UT-FR-1 to UT-FR-6, UT-FR-11: T20.1.2, T20.1.5, T20.1.9.
- UT-FR-7, UT-FR-8, UT-FR-9: T20.1.3, T20.1.6.
- UT-FR-10: T20.1.7. Tests: T20.1.8.
- UT-FR-12 to UT-FR-14: T20.2.1 to T20.2.3.
- UT-FR-15 to UT-FR-18: T20.3.2 to T20.3.5.
- UT-FR-19 to UT-FR-21: T20.4.1 to T20.4.4.
- UT-FR-22, UT-FR-23: T20.1.4, T20.1.10, T20.3.3 and every workflow edit.

## Counts

4 stories (S20.1 to S20.4), 22 repository tasks (10, 3, 5, 4) plus 2 consumer hand-off bundles
(website and crm, one each for S20.2 and S20.3 adoption). Planned effort 8 engineer-days,
equal to the org plan (3, 2, 2, 1).

## Proposed epic issue checklist (VilnaCRM-Org/ui-toolkit#211)

- [ ] S20.1 Signed release tarball with provenance
- [ ] S20.2 Consumer verification step
- [ ] S20.3 Automated bump rule
- [ ] S20.4 Not deployable, not discovered

Artifacts:

- `specs/211-signed-releases/research.md`
- `specs/211-signed-releases/brief.md`
- `specs/211-signed-releases/prd.md`
- `specs/211-signed-releases/architecture.md`
- `specs/211-signed-releases/epics-stories.md`
- `specs/211-signed-releases/readiness.md`
- `specs/211-signed-releases/run-summary.md`
