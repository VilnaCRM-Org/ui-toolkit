---
stepsCompleted: [1, 2, 3]
status: 'complete'
epic: 'E20'
issue: 'VilnaCRM-Org/ui-toolkit#211'
inputDocuments:
  - 'specs/211-signed-releases/research.md'
  - 'specs/211-signed-releases/brief.md'
---

# PRD - Sign ui-toolkit releases and automate consumer bumps (E20)

Predecessors: [research.md](research.md), [brief.md](brief.md). Successor:
[architecture.md](architecture.md).

Prefix: `UT-FR-n` and `UT-NFR-n` refine the org requirements of
`specs/issue-307-k8s-native-platform/prd.md` in VilnaCRM-Org/bootstrap-infrastructure#311.
Every requirement names the org FR or NFR it refines and the org story that delivers it.

## Executive summary

ui-toolkit is a library published as a tarball on GitHub releases. This PRD makes that
tarball verifiable with the org signing identities, ships the proof inside the release,
gives consumers a verify step and a bump PR, and pins the fact that the repository is never
deployed by the platform. No component, prop or export changes.

## Functional requirements

### Signing and publication (S20.1)

- UT-FR-1 (FR-62, ADR-25): The release workflow shall sign the exact tarball that it uploads
  with cosign keyless (GitHub OIDC, Fulcio, Rekor) and write a sigstore bundle.
- UT-FR-2 (FR-62, ADR-25): The release workflow shall sign the same tarball with the org
  cosign key and write a second sigstore bundle, so an air-gapped client can verify with a
  public key and no network.
- UT-FR-3 (FR-62, S6.2 AC 2): If the cosign key or its password is unavailable, the release
  workflow shall fail before it pushes the release commit or the tag. It shall never publish
  a keyless-only release.
- UT-FR-4 (FR-62): The release workflow shall attest build provenance for the uploaded
  tarball and attach the attestation bundle to the release.
- UT-FR-5 (FR-62): The release shall carry, attached in the single release-creating call:
  the tarball, `<tarball>.sha256`, the keyless bundle, the key bundle, the provenance bundle
  and `cosign.pub`. Nothing shall be attached after publication.
- UT-FR-6 (FR-62): The release workflow shall verify its own signatures (both bundles, the
  provenance bundle) before it pushes the commit and the tag.
- UT-FR-7 (FR-62): A single repository script shall verify a tarball against its bundles
  (keyless identity and issuer, public key) and exit non-zero for an unsigned tarball, a
  modified tarball, a signature by another identity and a signature by another key.
- UT-FR-8 (FR-62): The `release provenance` workflow shall, after publication, download the
  published assets and run the same verifier, in addition to its existing re-pack digest check.
- UT-FR-9 (FR-62): The daily `release asset check` shall fail when the newest release lacks
  any asset of UT-FR-5 (for releases from the first signed version on).
- UT-FR-10 (FR-62): The release dry run shall exercise signing and verification on every pull
  request with a throwaway key pair, and prove the negative cases, without needing org secrets.
- UT-FR-11 (FR-62, NFR-17): The creation, storage and rotation of the cosign key shall be a
  documented human-only step; no agent shall create or read the private key.

### Consumer verification (S20.2, ui-toolkit side)

- UT-FR-12 (FR-62): `CONSUMING.md` shall document the consumer verification contract:
  download, `cosign verify-blob` (keyless and key), `gh attestation verify`, the committed
  digest comparison, and the expected failures.
- UT-FR-13 (FR-62): The verifier of UT-FR-7 shall be usable by `website` and `crm` without
  network access to ui-toolkit at check time (vendored copy plus a committed public key).
- UT-FR-14 (FR-62): Fixtures (valid, unsigned, tampered, wrong identity, wrong key) shall back
  the documented behaviour so the consumer repositories can reuse them.

### Automated bump (S20.3)

- UT-FR-15 (FR-62): The repository shall publish a Renovate preset that, for a consumer
  repository, detects the `vilnacrm-ui-toolkit-<version>.tgz` release URL in `package.json`
  and proposes the next stable release.
- UT-FR-16 (FR-62): The preset shall open exactly one bump PR per release per consumer, label
  it, forbid automerge and ignore prereleases and the unsigned versions.
- UT-FR-17 (FR-62): The bump PR shall run the consumer's full CI including the signature
  verification of UT-FR-7 (vendored per UT-FR-13); a failing
  consumer build shall leave the PR unmerged (required
  checks, no automerge).
- UT-FR-18 (FR-62): The preset shall be validated offline in this repository on every change
  (`renovate-config-validator`), and a dry run against each consumer shall be recorded in the
  implementation PR's run summary.

### Not deployable, not discovered (S20.4)

- UT-FR-19 (FR-62, FR-44): A check shall fail when the repository gains a chart path
  (`deploy/`, `Chart.yaml`, `release.yaml`), a call to the platform workflows
  `service-publish.yml` or `service-ci.yml`, an image push to
  `ghcr.io/vilnacrm-org/ui-toolkit`, or a Storybook deploy that does not use the GitHub Pages
  flow (`actions/deploy-pages`).
- UT-FR-20 (FR-62, FR-44): The check shall run in `make lint` and in CI, and a fixture test
  shall prove it fails for each forbidden path and passes on the real tree.
- UT-FR-21 (FR-44): The org ApplicationSet fixture (S8.1) shall list ui-toolkit as a negative
  case: not discovered. The fixture is owned by bootstrap-infrastructure; this repository only
  records the dependency.

### Documentation and hygiene

- UT-FR-22 (FR-62): `CONSUMING.md`, `CONTRIBUTING.md` (release and supply-chain sections),
  and `README.md` (if it mentions verification) shall describe the signed release and the
  new make targets; `tests/bats/consumer_docs_contract.bats` and the make-target coverage
  files shall be updated in the same change.
- UT-FR-23 (FR-62): Every new action in a workflow shall be pinned to a full commit SHA with a
  `# v<semver>` comment, at a version at least 14 days old (NFR-28); cosign shall be pinned
  to an explicit version.

## Non-functional requirements

- UT-NFR-1 (NFR-11): Supply chain. Every artifact the repository ships (the tarball) is
  signed by an approved identity (the pinned `autorelease.yml@refs/heads/main` workflow
  identity and the org key) and verified in CI before and after publication. Measure: the
  verifier exits 0 on a release and non-zero on each negative fixture.
- UT-NFR-2 (NFR-17): Governance. Key creation, secret installation and rotation are human-only
  and recorded in the run ledger and the release runbook; the workflow never echoes a secret.
- UT-NFR-3 (NFR-12): Secrets. `COSIGN_PRIVATE_KEY` and `COSIGN_PASSWORD` are repository or
  organisation secrets only, read as `env://` values, never written to disk, never in logs;
  `make lint-secrets` stays green.
- UT-NFR-4 (NFR-28): Maintainability. cosign and the installer action are pinned; Dependabot
  (`github-actions`) keeps the action fresh; one place (a script) holds the identity strings.
- UT-NFR-5 (NFR-29): Execution through make. Signing, verification and the not-deployable
  check each have a make target; workflows call targets, not ad-hoc commands, wherever the
  existing workflows already do.
- UT-NFR-6 (NFR-31): Licences. cosign (Apache-2.0) and Renovate (AGPL-3.0, OSI-approved,
  used as an external tool, not shipped) are acceptable; nothing source-available is added.
- UT-NFR-7 (NFR-16): No static cloud credentials. Keyless signing uses the job's OIDC token
  (`id-token: write`, scoped to the signing job only).
- UT-NFR-8: Reproducibility and non-regression. The packed tarball stays byte-identical to
  what the existing re-pack check produces; no change to `make package` output; the
  `release provenance` digest comparison keeps passing.
- UT-NFR-9: Release safety. A signing, verification or key failure leaves no tag and no
  release (the existing push ordering contract of `autorelease_push_ordering.bats` extends).
- UT-NFR-10: Test discipline (`agents.md`). Every new script has Bats tests with positive,
  negative and edge cases; coverage and mutation thresholds are untouched; no threshold is
  lowered and no gate is skipped.
- UT-NFR-11: Documentation consistency. `make lint-md`, `make format-check`,
  `make lint-ci-paths` and the doc make-target coverage tests stay green.

## Traceability to org requirements

- FR-62: UT-FR-1 to UT-FR-20, UT-FR-22, UT-FR-23.
- FR-44: UT-FR-19 to UT-FR-21.
- NFR-11: UT-NFR-1. NFR-12: UT-NFR-3. NFR-16: UT-NFR-7. NFR-17: UT-NFR-2.
- NFR-28: UT-NFR-4, UT-FR-23. NFR-29: UT-NFR-5. NFR-31: UT-NFR-6.
- Repository-only quality bars: UT-NFR-8 to UT-NFR-11.

Totals: 23 functional requirements, 11 non-functional requirements.

## Acceptance criteria inherited from the org stories

- S20.1: given a release, when published, then the tarball verifies; given an unsigned
  tarball, when the consumer check runs, then it fails. Verification: cosign verify in CI.
- S20.2: given a signed release, when consumers install, then verification passes; given a
  tampered tarball, then it fails. Verification: CI in website and crm.
- S20.3: given a new release, when the rule runs, then both consumers get a PR; given a failing
  consumer build, when a bump PR opens, then it is not merged. Verification: Renovate dry run.
- S20.4: given the ApplicationSet, when it scans, then ui-toolkit is not discovered; given a
  chart path added, when CI runs, then it fails. Verification: fixture test.

## Out of scope and non-goals

- Admission policy, `ClusterImagePolicy`, any cluster artifact (strategy section 5: none).
- Rewriting history: v0.8.0 and earlier stay unsigned.
- Moving to the npm registry or changing how consumers install (still a release URL).
