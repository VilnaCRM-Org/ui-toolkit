---
stepsCompleted: [1, 2, 3]
status: 'complete'
epic: 'E20'
issue: 'VilnaCRM-Org/ui-toolkit#211'
verdict: 'READY WITH CONDITIONS (independent review round 3 of the RR2 bundle, 2026-12-06)'
inputDocuments:
  - 'specs/211-signed-releases/prd.md'
  - 'specs/211-signed-releases/architecture.md'
  - 'specs/211-signed-releases/epics-stories.md'
---

# Implementation Readiness - E20 (ui-toolkit)

Predecessors: [prd.md](prd.md), [architecture.md](architecture.md),
[epics-stories.md](epics-stories.md).

## Verdict

Author check: **PASS**. Independent review (see "Independent review"): **READY WITH
CONDITIONS**. Review round 2 changed the release design (three-job split, key-only dry-run
switches, extra provenance checks, T20.1.9 parts A and B); review round 3 re-reviewed that
change independently, fixed its findings, and its verdict covers the bundle as it stands now
(see "Verdict of the independent review").

## Checks and results

- Artifact chain complete: research, brief, prd, architecture, epics-stories, readiness, and
  run-summary exist and link their predecessors. PASS.
- Org traceability: every UT-FR and UT-NFR names the org FR or NFR it refines (FR-62, FR-44,
  NFR-11, NFR-12, NFR-16, NFR-17, NFR-28, NFR-29, NFR-31). Org stories S20.1 to S20.4 keep
  their IDs, repositories, sizes (3, 2, 2, 1 days) and acceptance criteria. PASS.
- Coverage: UT-FR-1 to UT-FR-23 each map to at least one task (coverage map in
  epics-stories.md); UT-NFR-8 to UT-NFR-11 are cross-cutting rules in the common-rules block
  and in T20.1.8. PASS.
- Facts match the code read in this repository: workflow names and steps, the single
  `gh release create` call, the push-ordering contract, `verify-release-asset.sh`, the daily
  asset check, the `GITLEAKS_IMAGE` digest-pin pattern, the `make-target-coverage.tsv` format,
  the Pages deploy action, the absence of `deploy/`, `Chart.yaml` and `release.yaml`
  (`git ls-files` empty for those). PASS.
- Repository rules respected by the plan: files only under `.github/`, `scripts/ci/`,
  `tests/bats/`, `specs/` and docs (no new root file, so no `Dockerfile` COPY change);
  commit form `<type>(#211): <subject>`; SHA-pinned actions; no threshold change; no
  protected-config edit. PASS.

## Findings

- F1 (resolved in the bundle): signing after publication cannot attach assets because releases
  are immutable. Resolved by ADR-E20-1 (sign before release creation).
- F2 (resolved): provenance subject was a re-pack. Resolved by ADR-E20-3 (subject is the
  uploaded tarball; re-pack kept as reproducibility proof) and risk R-E20-7 (source commit
  semantics).
- F3 (resolved): the consumer digests file is not updated by a plain Renovate URL bump.
  Resolved by ADR-E20-4 and spike T20.3.1 with a documented fallback.
- F4 (accepted risk): keyless signing cannot be exercised in the pull-request dry run
  (R-E20-8). The real release and the post-release verification cover it.
- F5 (open, non-blocking): Q-E20-1, the Renovate flavour, is an org decision outside this
  repository. The recommended answer is recorded; S20.3 starts with the spike.
- F6 (open, non-blocking, human): T20.1.9 part A (the S6.2 key, both org secrets visible to this
  repository, `config/cosign.pub`) gates the merge: the `autorelease.yml` PR must wait for it,
  because merging first makes every release fail closed (UT-FR-3). T20.1.9 part B (first signed
  release verified) is post-merge and gates nothing.
- F7 (note): S20.4 depends on S8.1 per the org plan; only the ApplicationSet negative fixture
  waits for it. The repository check does not.

## Blocking findings

None.

## Independent review

- Reviewer: independent readiness agent (did not write the bundle).
- Date: 2026-12-06.
- Inputs: the seven bundle files; the org bundle `specs/issue-307-k8s-native-platform/` in
  bootstrap-infrastructure (migration-strategy.md v1.0, prd.md, epics.md S20.1 to S20.4 and
  S6.2); this repository's release workflows, `scripts/ci/`, `tests/bats/`, `Makefile`,
  `package.json`, `CONSUMING.md`, `Dockerfile`; the `website` and `crm` checkouts.
- Checks run: org consistency (stories, sizes, dependencies, FR and NFR ids); every UT-FR and
  UT-NFR mapped to a task with an acceptance test; negative and edge cases in the acceptance
  criteria; ordering (key before merge, immutable releases, Renovate preset, consumer pins);
  every claim about current files read back from the code; every current-state path in the
  bundle exists; `bun scripts/ci/check-referenced-paths.ts` passes.

### Independent findings

Format: ID, severity, finding, disposition.

- IR1 (MAJOR): The "crm on React 18.3 and MUI 7" blocker (research, brief, architecture R-E20-3,
  S20.2 hand-off) is false: crm `main` pins React 19.3.1, `@mui/material` ^9.6.0 and v0.8.0. The
  claim was copied from a stale `CONSUMING.md` sentence. Disposition: fixed; bundle corrected;
  T20.2.1 now corrects `CONSUMING.md`.
- IR2 (MAJOR): Moving provenance into the release job (ADR-E20-3) breaks the existing
  `release_provenance.bats` contract tests, and section 6 kept attestation permissions on a workflow
  that no longer attests. Disposition: fixed; T20.1.6 removes the attest step and drops permissions;
  T20.1.8 inverts those tests.
- IR3 (MAJOR): Consumer ordering deadlock: R-E20-2 bumped only after the verify gate landed, but the
  gate cannot pass on the unsigned v0.5.0 or v0.8.0 pins. Disposition: fixed; the gate PR also moves
  the pin to the first signed release; Renovate PRs follow (R-E20-2, hand-off, graph).
- IR4 (MINOR): The T20.1.9 merge gate (secrets before the `autorelease.yml` change merges) was only
  in readiness F6, not in the story or the graph. Disposition: fixed; S20.1 merge gate and graph
  edge added.
- IR5 (MINOR): The committed path of the public key that the release uploads as `cosign.pub` was
  unspecified (and a root file would need a `Dockerfile` COPY). Disposition: fixed;
  `config/cosign.pub`.
- IR6 (MINOR): Forbidden-item lists differed between UT-FR-19, ADR-E20-5 (vague
  `.templatesyncignore`-style markers) and the T20.4.3 fixtures (no `service-ci.yml`, empty
  `deploy/` or values file). Disposition: fixed; one aligned list.
- IR7 (MINOR): No negative test kept the key-only `SIGN_DRY_RUN` switch out of the real release;
  `release_dry_run.bats` order contract not mentioned. Disposition: fixed; added to T20.1.8.
- IR8 (MINOR): S20.3 acceptance criteria had no negative or edge case (prerelease, unsigned version,
  already current, `automerge` true). Disposition: fixed; four criteria added.
- IR9 (MINOR): UT-FR-18 said the dry run is recorded "in each consumer"; T20.3.5 records it in the
  implementation PR run summary. Disposition: fixed; aligned on the run summary.
- IR10 (MINOR): Wrong cross-references: ADR-E20-4 "spike S20.3-T1" and brief "architecture.md
  section 4" for the asset list. Disposition: fixed; T20.3.1 and section 3.1.
- IR11 (MINOR): `lint-renovate-preset` pulls a large image inside `make lint`, unlike the host-only
  `lint-secrets` pattern. Disposition: fixed; T20.3.3 allows the host-only pattern and requires the
  choice to be recorded.
- IR12 (MINOR): `id-token: write` on the single release job is visible to the third-party changelog
  action. Disposition: fixed by review round 2 (RR2-1); signing moved to a separate `sign` job.
  The action's remaining influence on what is signed is a residual risk (R-E20-9, RR3-4).
- IR13 (MINOR): Org NFR-29 prefers Python helpers over new bash; the bundle adds bash scripts.
  Disposition: accepted; the clause is bootstrap-scoped; repository has no Python toolchain; note in
  architecture section 3.3.
- IR14 (MINOR): The preset skips the NFR-28 14-day age for the first-party package. Disposition:
  accepted; NFR-28 targets third-party pins; deviation stated in T20.3.2.
- IR15 (MINOR): No task checks that the repository carries no GitHub discovery topic (story text
  says "no chart or discovery topic"). Disposition: accepted; FR-44 discovery needs an AppProject in
  `platform/projects` and `deploy/chart/release.yaml`; both absences are covered (T20.4.3, S8.1
  fixture).

Counts: 0 BLOCKING, 3 MAJOR, 12 MINOR; 12 fixed, 3 accepted, 0 open (IR12 moved from accepted
to fixed by RR2-1).

### Review round 2 (cubic-dev-ai review 6207617307 on PR #212)

Each finding was checked against the bundle and the real workflow files before any change.

- RR2-1 (P1, valid): single-job `id-token` exposure. Fixed: three-job split (ADR-E20-1, T20.1.5,
  R-E20-9, section 6).
- RR2-2 (P1, valid): the dry run could not satisfy a verifier that demands both bundles and
  provenance. Fixed: `SIGN_DRY_RUN` and `VERIFY_DRY_RUN` key-only pair, never set by the release
  (T20.1.3, T20.1.7, T20.1.8).
- RR2-3 (P1, valid): provenance names the triggering commit while the tarball carries the release
  commit's `package.json`. Fixed: ADR-E20-3 states what is proven and adds the tag-parent and
  re-pack checks (T20.1.6, R-E20-7).
- RR2-4 (P2, valid): F6 wording. Fixed: single rule, part A gates the merge.
- RR2-5 (P2, valid): `lint-renovate-preset` had no automerge assertion. Fixed: the target runs a
  `jq` assertion (T20.3.3).
- RR2-6 (P2, valid): T20.1.9 could not both gate the merge and end with a signed release. Fixed:
  split into part A (pre-merge) and part B (post-merge).
- RR2-7 (P2, valid): Q-E20-1 was reported as answered. Fixed in run-summary.
- RR2-8 (P2, valid): README.md omitted from the docs list. Fixed (architecture 3.3).
- RR2-9 (P2, valid): offline `gh attestation verify --bundle` needs a trusted root. Fixed: offline
  claim narrowed to the key bundle; trusted-root route documented (ADR-E20-3, T20.2.1).
- RR2-10 to RR2-14 (P3, valid): six assets named in the brief; v0.5.0 to v0.8.0 is three minor
  versions; UT-FR-17 points to UT-FR-7 and UT-FR-13; own reason for
  `ci-infrastructure-refactoring`; header of architecture 3.3 no longer says "all additive".

### Review round 3 (independent, RR2)

- Reviewer: independent readiness agent; did not write review round 2 (commit 3591e99).
- Inputs: the seven bundle files at the head of PR #212; the real
  `.github/workflows/autorelease.yml`, `release-provenance.yml` and `release-dry-run.yml`;
  cubic-dev-ai review 6207702131 (five comments on the bundle).
- Checks run: every RR2 change read against the current workflows (job names, step guards,
  changelog inputs, token handling, permissions); cross-references between brief, prd,
  architecture, epics-stories and readiness (six assets, part A and part B of T20.1.9, the merge
  gate, the dry-run switches, the provenance checks, R-E20-9); task counts, story sizes, the
  dependency graph and the FR coverage map; the acceptance criteria for a non-releasable push.

Format: ID, severity (source), finding, disposition.

- RR3-1 (MAJOR; cubic 4814588828, P1): the split dropped today's
  `steps.changelog.outputs.skipped == 'false'` guard, so `sign` and `publish` would run on a
  push that cuts no release. Fixed: `build` exposes `skipped`, `tag` and `version` as job
  outputs; `sign` and `publish` run only `if: needs.build.outputs.skipped == 'false'`; new
  acceptance criterion; Bats assertion in T20.1.8 (T20.1.5, ADR-E20-1, section 3, section 5).
- RR3-2 (MAJOR; own): `publish` was declared `needs: sign` but reads the tag, version and
  release notes of `build`; a job can read `needs.<job>.outputs` only for jobs it lists.
  Fixed: `needs: [build, sign]` in T20.1.5, section 3, R-E20-6 and the T20.1.8 assertion.
- RR3-3 (MAJOR; own): `autorelease.yml` runs the changelog action without `skip-git-pull`, so it
  pulls `main`; a push that lands while the run is queued makes the release commit's parent, and
  the packed code, differ from `github.sha`, the source the attestation records. The
  tag-parent check of ADR-E20-3 would then fail on a genuine release, or the attestation would
  name the wrong source. Fixed: `skip-git-pull: true` (the dry run already sets it), `publish`
  asserts the parent before the push, Bats assertion (T20.1.5, T20.1.8, ADR-E20-3).
- RR3-4 (MAJOR; cubic 4814588843, P2): R-E20-9 was marked resolved, but the third-party
  changelog action still runs in `build` before `make package` and can change what `sign`
  signs. Fixed: R-E20-9 is now a residual risk naming the action, with the mitigations that
  actually apply (SHA pin; `publish` refuses a release commit that is not a child of
  `github.sha` or touches files other than `package.json` and `CHANGELOG.md`; post-publication
  re-pack digest check for uncommitted changes) and an explicit statement that the `.sha256`
  sidecar is not a mitigation because `build` writes it from the same `dist/`. Section 6 no
  longer says "resolved". The residual itself is accepted; a re-pack in `sign` is recorded as an
  optional follow-up.
- RR3-5 (MINOR; cubic 4814588839, P2): T20.1.9 part B said every failure is fixed by cutting
  the next version. Fixed: a run that fails closed fails before the tag push, so the fix is to
  repair the key or secret and re-run; cutting the next version applies only to failures found
  after publication (T20.1.9, architecture section 5, brief risks).
- RR3-6 (MINOR; own): `publish` was said to "hold the App token", but
  `actions/create-github-app-token` revokes the token when the `build` job ends. Fixed:
  `publish` mints its own token (T20.1.5, ADR-E20-1).
- RR3-7 (MINOR; own): `sign` and `publish` run `make` targets and scripts but had no checkout.
  Fixed: both check out `github.sha` with `persist-credentials: false`, so the scripts come from
  the reviewed tree, not from the build job's artifact (T20.1.5, section 3).
- RR3-8 (MINOR; own): the `VERIFY_DRY_RUN` guard keyed on `GITHUB_WORKFLOW`, which holds the
  display name ("generate changelog and create release"), not the file; `SIGN_DRY_RUN` had no
  guard at all. Fixed: both scripts reject their switch when `GITHUB_WORKFLOW_REF` names
  `autorelease.yml`; Bats assertion (T20.1.2, T20.1.3, T20.1.8, architecture 3.3).
- RR3-9 (MINOR; own): S20.1 acceptance criteria said "the release job" and had no case for a
  non-releasable push. Fixed: criteria name the `sign` and `publish` jobs and add the skip case.
- RR3-10 (MINOR; own): the dependency graph showed story ordering only, not the order inside
  S20.1 (spike, scripts, make targets, workflows). Fixed: one task-level line added.
- RR3-11 (MINOR; cubic 4814588846, P3): run-summary still said 11 fixed and 4 accepted after
  IR12 moved to fixed. Fixed: 12 fixed, 3 accepted, plus rounds 2 and 3 recorded.
- RR3-12 (MINOR; cubic 4814588831, P2): the verdict predated RR2. Fixed: this section; the
  verdict below covers the current bundle.

Checked and consistent, no change: 4 stories and 22 tasks (10, 3, 5, 4), 8 engineer-days; the
FR coverage map (UT-FR-1 to UT-FR-23); the six assets in brief, prd, architecture 3.1, T20.1.5
and T20.1.6; T20.1.9 parts A and B in the story, the graph, F6 and condition 1; the
post-release workflow dropping `id-token` and `attestations` in T20.1.6, section 6 and
T20.1.8; the key-only switches never set by the release workflow (T20.1.7, T20.1.8).

Counts for round 3: 0 BLOCKING, 4 MAJOR, 8 MINOR; 12 fixed, 0 open; one residual risk accepted
(R-E20-9).

### Review round 4 (automated review of PR #212, five findings)

Each finding was checked against the repository, the real release workflow and the Alpine
package index before any change.

- RR4-1 (MAJOR, valid): `nodejs=22.23.5-r0` in `Dockerfile` is not served by Alpine 3.22; the
  base image is Alpine 3.22.5 and the index lists `22.24.0-r0` (it depends on ICU 76, the pinned
  `icu-data-full=76.1-r1`). Fixed: pin `22.24.0-r0`. Every other pin of `Dockerfile` was checked
  against the index and exists; `Dockerfile.playwright` and `Dockerfile.rca` carry no Alpine pins.
- RR4-2 (MINOR, not adopted): the finding asked for kebab-case names for the new Bats files.
  All 36 existing files in `tests/bats/` use underscores, so the three new files keep that
  convention (`release_signing.bats`, `not_deployable.bats`, `renovate_preset.bats`) and the
  directory keeps one naming style. A rename of the whole suite is a separate decision.
- RR4-3 (MINOR, valid): one recovery paragraph covered failures before and after the tag push.
  Fixed: architecture section 5 separates them. After the tag push a full re-run stops at the
  version preflight; only the `publish` job is re-run, and only while `main` holds the release
  commit, the tag points at it and no release exists.
- RR4-4 (MINOR, valid): T20.2.2 omitted the verifier's dependencies. Fixed: the vendor step
  copies `release-signing-policy.sh` and names `gh` as a required tool.
- RR4-5 (MINOR, valid): the consumer flow fetched the tarball twice. Fixed: the install uses the
  verified local file, or the installed package is compared with the verified digest; the
  tampered-tarball acceptance criterion is kept.

Counts for round 4: 0 BLOCKING, 1 MAJOR, 4 MINOR; 4 fixed, 1 not adopted (RR4-2), 0 open. No
readiness check row or verdict changes.

### Review round 5 (automated review of the round 4 changes, two findings)

- RR5-1 (MINOR, valid): the round 4 fallback compared a hash of the installed package with the
  verified digest, but the digest covers the `.tgz` bytes, not the extracted files. Fixed: the
  check runs on the archive before install, and when the URL pin stays in `package.json` CI
  points the dependency at the verified local file in an uncommitted working copy. An
  independent check showed `bun add --no-save` unusable here (bun 1.3.5 stops with a dependency
  loop; bun 1.4.4 still fetches the URL), so the plan does not name it.
- RR5-2 (MINOR, valid): the round 4 recovery text let a maintainer attach assets with
  `gh release create` when a release already existed, which that command cannot do, and an
  immutable release takes no more assets. Fixed: a hand-made release only when no published
  release exists for the tag (a leftover draft is deleted first); otherwise cut a new version.

Counts for round 5: 0 BLOCKING, 0 MAJOR, 2 MINOR; 2 fixed, 0 open. No readiness check row or
verdict changes.

### Verdict of the independent review

**READY WITH CONDITIONS** for the bundle as it stands after review round 5, including every
review round 2 change (three-job split, `SIGN_DRY_RUN` and `VERIFY_DRY_RUN`, tag-parent and
re-pack provenance checks, T20.1.9 parts A and B). No blocking finding is open. Conditions:

1. T20.1.9 part A (human, NFR-17): the S6.2 key pair, both organisation secrets visible to this
   repository and `config/cosign.pub` exist before the PR that edits `autorelease.yml` merges.
   Part B (first signed release verified) follows the merge.
2. T20.3.1 answers Q-E20-1 (Renovate flavour) before T20.3.2 starts.
3. The ApplicationSet negative fixture of S20.4 waits for S8.1; the repository check does not.

Accepted residual (not a condition): R-E20-9, the third-party changelog action running before
packaging in `build`; mitigations and the optional re-pack-in-`sign` follow-up are in
architecture section 8.
