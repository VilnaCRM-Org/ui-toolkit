---
stepsCompleted: [1]
status: 'complete'
epic: 'E20'
issue: 'VilnaCRM-Org/ui-toolkit#211'
inputDocuments:
  - 'agents.md, CONTRIBUTING.md, CONSUMING.md'
  - '.github/workflows/autorelease.yml'
  - '.github/workflows/release-provenance.yml'
  - '.github/workflows/release-asset-check.yml'
  - '.github/workflows/release-dry-run.yml'
  - 'scripts/ci/verify-release-asset.sh'
  - 'scripts/ci/write-release-checksum.sh'
  - 'Makefile (package, lint-licenses)'
  - 'website and crm: package.json, Makefile lint-ui-toolkit, config/ui-toolkit-checksums.json'
  - 'specs/issue-307-k8s-native-platform/ in VilnaCRM-Org/bootstrap-infrastructure#311'
---

# Research - Sign ui-toolkit releases and automate consumer bumps (E20)

Repository: `VilnaCRM-Org/ui-toolkit`. Epic issue: `VilnaCRM-Org/ui-toolkit#211`.
Org source of truth: `specs/issue-307-k8s-native-platform/` in
VilnaCRM-Org/bootstrap-infrastructure#311 (migration-strategy.md section 5 row `ui-toolkit`,
prd.md FR-62, epics.md E20 with S20.1 to S20.4, architecture.md ADR-25).

> Assumption: the strategy v1.0 approval of 2026-12-06 is final. This bundle plans the
> ui-toolkit part of E20 only. It does not re-open "KEEP, not deployable" or the dual
> cosign signing decision (ADR-25).

## 1. What the org plan asks of this repository

- FR-62: ui-toolkit publishes cosign-signed release tarballs with provenance and an
  automated bump rule for website and crm. It is not deployable and not discovered.
  Storybook stays on GitHub Pages.
- Strategy section 5: `ui-toolkit` is "KEEP, not deployable". No chart, no AppProject, no
  topic, no database, no Kafka, no metrics endpoint. Section 3.10 and ADR-25 sign every
  release artifact with cosign keyless (GitHub OIDC, Fulcio, Rekor) and with a cosign key
  (for air-gapped clients with a custom trust root).
- Epic E20 depends on E6 (supply chain, S6.2 owns the cosign key custody) and E8 (S8.1 owns
  ApplicationSet discovery). Stories: S20.1 (3 days), S20.2 (2 days, website, consumer side),
  S20.3 (2 days), S20.4 (1 day). Total 8 engineer-days.
- Phase P4, assumption BP-3 of the org product brief: deliverable in P4 or earlier because the
  strategy gives E20 no phase of its own.

## 2. Current state of the release pipeline (read from the code)

The repository is a React 19 / MUI 9 component library, `@vilnacrm/ui-toolkit`, version 0.8.0
at the time of writing. It is published only as a tarball attached to a GitHub release, not to
the npm registry.

### 2.1 Release path

- `.github/workflows/autorelease.yml` runs on every push to `main` (paths-ignore
  `package.json`, `CHANGELOG.md`). Job permissions: `contents: write` only. It generates a
  release token from the org GitHub App (`VILNACRM_APP_ID`, `VILNACRM_APP_PRIVATE_KEY`), runs
  `scripts/ci/check-release-version.sh`, runs `TriPSs/conventional-changelog-action` with
  `git-push: false`, then `make start-bun`, `make package`, `make lint-licenses`, pushes the
  release commit and then the tag, and finally runs `gh release create` with two assets: the
  tarball `vilnacrm-ui-toolkit-<version>.tgz` and `<tarball>.sha256` (written by
  `scripts/ci/write-release-checksum.sh`).
- The order "licence gate, then push commit, then tag, then release" is pinned by
  `tests/bats/autorelease_push_ordering.bats` so a failing gate leaves no tag.
- `make package` builds with `node ./build.config.mjs`, runs `npm pack`, checks the tarball with
  `scripts/ci/verify-package-tarball.sh` and copies `dist/` back to the host. The tarball is
  byte-identical to what `npm publish` would upload.

### 2.2 Existing integrity controls

- `.github/workflows/release-provenance.yml` runs on `release: published`
  (permissions `contents: read`, `id-token: write`, `attestations: write`). It re-packs the
  tarball from the release tag, runs `make lint-licenses`, attests build provenance with
  `actions/attest-build-provenance` (subject `dist/*.tgz`) and runs
  `scripts/ci/verify-release-asset.sh`, which compares the release API's server-computed
  `digest` and the `.sha256` sidecar with the re-pack.
- `.github/workflows/release-asset-check.yml` runs daily and fails when the newest `vX.Y.Z`
  tag has no release, the release lacks `vilnacrm-ui-toolkit-<v>.tgz`, or the last
  `autorelease.yml` run on `main` did not conclude `success`.
- `.github/workflows/release-dry-run.yml` runs on pull requests, nightly and on dispatch, and
  exercises the changelog and the `make package` path without publishing.
- `.github/rulesets/protect-release-tags.json` blocks deletion, update and non-fast-forward
  on tags `v*` and `[0-9]*`.
- `CONSUMING.md` already tells consumers to run `gh attestation verify` and to compare the
  tarball with a SHA-256 committed in the consumer repository.

### 2.3 Gap against FR-62

- The attestation is a GitHub-native SLSA provenance attestation. It is created after the
  release is published, from a re-pack, and it is not a release asset. There is **no cosign
  signature of any kind**: nothing is verifiable with `cosign verify-blob`, and nothing is
  verifiable offline (the attestation lives in the GitHub attestations API).
- No cosign key exists for this repository. The org key is created by S6.2 (human-only).
- The release gets its assets in one `gh release create` call. `CONSUMING.md` states that
  releases are immutable, so every signature must exist before that call. A signing step in
  `release-provenance.yml` (which runs after publication) could not attach its output.
- There is no consumer bump rule. `website` pins `v0.5.0` and `crm` pins `v0.8.0` as full
  tarball URLs in `package.json`. Both use Dependabot for npm or bun, and Dependabot does not
  rewrite a release-asset URL dependency. Neither consumer has a `renovate.json`.
- There is no check that ui-toolkit stays non-deployable. Today it is true by absence: no
  `deploy/` directory, no `Chart.yaml`, no `release.yaml`, and `storybook-deploy.yml` publishes
  to GitHub Pages with the Pages artifact flow.

## 3. Consumer facts that constrain the design

- `website` (`config/ui-toolkit-checksums.json`, `make lint-ui-toolkit`, `make update-ui-toolkit`,
  `scripts/verifyUiToolkit.cli.mjs`) and `crm` (same file name, `scripts/ci/verify-ui-toolkit.mjs`,
  issue #250) both verify per-file SHA-256 digests of the installed `build/` artifacts against
  a committed JSON, because bun records no `sha512` for a remote tarball. A version bump
  therefore changes three things at once: the tarball URL in `package.json`, `bun.lock`, and
  the digests file. A bump PR that changes only the first two fails `lint-ui-toolkit` by design.
- Both consumers already require a clean `make lint` and their CI to merge. A failing consumer
  build keeps a bump PR from merging without any new rule, as long as no automerge is enabled.
- `crm` already satisfies the peers: its `package.json` on `main` pins React 19.3.1 and
  `@mui/material` ^9.6.0 and installs v0.8.0. The `CONSUMING.md` sentence that still calls
  `crm` "React 18.3 and MUI 7" is stale and is corrected by T20.2.1. A bump PR can still fail
  for any other reason; that is the "failing consumer build is not merged" case of S20.3, not a
  defect of the rule.

## 4. Technology findings

- cosign `sign-blob` supports keyless signing (OIDC token from `id-token: write`, Fulcio
  certificate, Rekor entry) and key signing (`--key env://COSIGN_PRIVATE_KEY` with
  `COSIGN_PASSWORD`). Both can write a sigstore bundle with `--bundle`. `verify-blob` takes
  `--certificate-identity` and `--certificate-oidc-issuer` for keyless, and `--key cosign.pub`
  for the key path. The exact flags and the default bundle format differ between cosign 2.x
  and 3.x, so the cosign version is chosen and pinned by task T20.1.1 (spike), not assumed here.
- `sigstore/cosign-installer` is the standard way to put cosign on a GitHub runner. Every
  `uses:` in this repository must be pinned to a full commit SHA with a `# v<semver>` comment
  (CONTRIBUTING.md, "Supply-chain pinning and inventory"), and a version at least 14 days old
  (org NFR-28). cosign is Apache-2.0, which satisfies NFR-31.
- `actions/attest-build-provenance` already in use returns the attestation bundle path as an
  output. Running it in `autorelease.yml`, before release creation, on the exact tarball that is
  uploaded, makes the provenance a release asset and makes its subject the shipped bytes.
- Renovate can bump a URL dependency through a `customManagers` regex manager with the
  `github-release-attachments` datasource, which also reports the asset digest. Whether the
  digest and `bun.lock` can be refreshed by Renovate itself (`postUpgradeTasks`) depends on a
  self-hosted run; the org plan (E4) says Renovate opens add-on bump PRs, but does not say
  whether it is the hosted app or self-hosted. This is open question Q-E20-1.
- Dependabot cannot do this job (no regex manager, no release-attachment datasource).

## 5. Stories and the repository that owns the work

- S20.1 `ui-toolkit`: signing, bundle assets, verification script, workflow changes, key secrets.
- S20.2 `website` (and `crm`): consumer verification. The work lands in those repositories. The
  ui-toolkit side is the published contract (`CONSUMING.md`), the verifier script they can
  vendor, and fixtures proving the unsigned and tampered cases fail.
- S20.3 `ui-toolkit`: the bump rule. A shareable Renovate preset in this repository plus the
  consumer `renovate.json` entries (consumer side) and a dry run.
- S20.4 `ui-toolkit`: a fixture-tested check that the repository has no chart path and no
  discovery topic, and that Storybook still deploys through GitHub Pages. The ApplicationSet
  half of the acceptance criterion is a negative fixture owned by S8.1 in bootstrap-infrastructure.

## 6. Constraints taken from this repository's rules

- Only `make` targets are the entry points. Tests live under `tests/`, mirrored by layer; shell
  scripts are covered by Bats under `tests/bats/` (`agents.md` coverage contract, CONTRIBUTING).
- New root-level files need a `COPY` line in the `Dockerfile`. This plan adds only files under
  `.github/`, `scripts/ci/`, `tests/bats/`, `docs` or `specs/`, which are already copied.
- Commit and PR title form `<type>(#<issue>): <subject>`; `commitlint` and a workflow enforce it.
- Quality thresholds, `CODEOWNERS`, rulesets, `.github/workflows/**` review by the owner are
  never loosened to pass a gate. Editing `autorelease.yml` is a normal reviewed change, not a
  protected-config edit, but it needs the code owner's review (`* @Kravalg`).
- `.markdownlintignore` lists `specs/`, so planning artifacts are not linted by `make lint-md`,
  yet `prettier . --check` still covers them (only `.github` and the listed dirs are ignored).

## 7. Open questions with recommended answers (auto-resolved)

- Q-E20-1: Renovate hosted app or self-hosted? Recommended: use the org Renovate that E4
  introduces; if it is hosted, the bump PR carries the URL and `bun.lock` change and a
  consumer workflow refreshes the digests file (see ADR-E20-4 in `architecture.md`).
- Q-E20-2: Which cosign key signs ui-toolkit? Recommended: the same org key pair as S6.2, so one
  trust root and one rotation runbook. Custody is human-only (NFR-17).
- Q-E20-3: What about releases before the first signed one (v0.8.0 and earlier)? Recommended:
  they stay unsigned and immutable; consumers move to the first signed release before the
  enforcing check is switched on.
- Q-E20-4: Does the bump rule also cover `devDependencies`-style pins in other repos? Recommended:
  no. Only website and crm consume the tarball (FR-62).
