---
status: 'complete'
epic: 'E20'
issue: 'VilnaCRM-Org/ui-toolkit#211'
---

# Run Summary - E20 planning bundle (ui-toolkit)

Execution ledger of the planning run of 2026-12-06. Planning only: no production code, no
workflow and no Makefile was changed; the bundle is `specs/211-signed-releases/`. One exception
at the root: commits e05f479 and 9d9142f re-pin OS packages in `Dockerfile`, `Dockerfile.rca` and
`Dockerfile.playwright` (versions the mirrors no longer served, and patched base-image packages
the OS scan flagged), so the CI images build and scan clean. Base image digests are unchanged.

## Stages run

- Plugin: `react-frontend-sdlc` (`/fe-sdlc-plan` chain), followed by hand because the plugin
  commands are not installed in the worker session. The six-artifact chain was written in
  order: research.md, brief.md, prd.md, architecture.md, epics-stories.md, readiness.md. The
  plugin's `MAX_ITERATIONS=5` loop ran 1 iteration (author check, see readiness.md).
- Repository rules first: `agents.md`, `CLAUDE.md`, `CONTRIBUTING.md`, `CONSUMING.md` read.
  The repository has no `.claude/skills/` directory (only `.claude/hooks` and
  `.claude/settings.json`), so the repository-skill triage list is empty and the plugin's
  skills carry the verdicts below.
- Inputs read: org bundle in VilnaCRM-Org/bootstrap-infrastructure#311 (strategy section 5,
  prd FR-62, epics E20 and S6.2, S8.1, ADR-25), release workflows and scripts of this
  repository, and the consumer facts in the `website` and `crm` checkouts (package.json pin,
  Makefile `lint-ui-toolkit`, `config/ui-toolkit-checksums.json`, dependabot).
- Independent review of the readiness: run on 2026-12-06 by an independent readiness agent
  after the author check. Verdict READY WITH CONDITIONS; 3 MAJOR and 12 MINOR findings, 12
  fixed in the bundle and 3 accepted (readiness.md, "Independent review"; IR12 moved from
  accepted to fixed in round 2). A second round addressed the 14 cubic-dev-ai comments of
  review 6207617307 (readiness.md, "Review round 2"). A third, independent round re-reviewed
  the round 2 design change and the five cubic-dev-ai comments of review 6207702131: 4 MAJOR
  and 8 MINOR findings, all 12 fixed, R-E20-9 kept as an accepted residual risk; verdict READY
  WITH CONDITIONS for the current bundle (readiness.md, "Review round 3"). A fourth round
  addressed five findings of the automated review of PR #212 (1 MAJOR, 4 MINOR; four fixed, and
  the kebab-case rename of the new Bats files not adopted because the suite uses underscores):
  the unserved `nodejs` pin in `Dockerfile`, the split recovery guidance around the tag push,
  the verifier's vendor dependencies and the install of the verified tarball (readiness.md,
  "Review round 4"). A fifth round fixed two MINOR findings on those changes: the digest is
  checked on the archive before install and the verified local file is installed without a
  second fetch, and a published release is never amended (readiness.md, "Review round 5").

## Assumptions recorded

- Bundle folder is flat `specs/211-signed-releases/`, not `planning-artifacts/`, following the
  plugin's `specs/<slug>/` rule; existing per-feature bundles use the same split.
- Q-E20-2 to Q-E20-4 (research.md section 7) were answered with the recommended option; Q-E20-1
  (Renovate flavour) stays open until spike T20.3.1 (readiness F5).
- Scripts stay in bash with `jq`.

## Commands run and results

- `git checkout -b claude/vilnacrm-sdlc-orchestrator-xcu1qj` from `main`: created (no prior
  branch).
- `bun x prettier --check specs/211-signed-releases`: pass ("All matched files use Prettier
  code style").
- `bun x markdownlint-cli --ignore-path /dev/null specs/211-signed-releases/*.md` with the
  repository `.markdownlint.yaml` (the `specs/` directory is normally ignored by
  `.markdownlintignore`, so the ignore file was bypassed to lint the bundle anyway): pass
  after fixing MD040 and MD024 findings.
- Review round 4: the `x86_64` `main` and `community` indexes of Alpine v3.22 were downloaded and
  parsed; the base image reports Alpine 3.22.5; `nodejs` is served as `22.24.0-r0` (not
  `22.23.5-r0`) and the other 21 pins of `Dockerfile` match the index exactly. A trial
  `apk add` in the base image could not be shown in this sandbox, so the index is the evidence.
- `bun scripts/ci/check-referenced-paths.ts`: pass ("Referenced-path check passed across 32
  file(s)"). The bundle adds only `specs/` files; the separate Dockerfile re-pins add no new
  root file, so the `Dockerfile` `COPY` list needs no change.
- Dockerfile re-pins (e05f479, 9d9142f, 0fd3851): each pin was read from the digest-pinned base
  image (`apk update && apk policy <pkg>`, `apt-cache policy <pkg>`). `docker build` of every
  target passed: `Dockerfile` default and `INSTALL_CHROMIUM=true`, `Dockerfile.rca` and
  `Dockerfile.playwright` (built from scratch copies that only add the sandbox proxy CA; the
  committed files carry no CA). Trivy at the repository's pinned digest with `--scanners vuln
--severity HIGH,CRITICAL --ignore-unfixed --pkg-types os` on each built image: 0 findings.
  hadolint with `.hadolint.yaml` on the three Dockerfiles: exit 0 (DL3066 info only). The
  package lists are sorted byte-wise for the SonarCloud `docker:S7018` rule. The make scan
  targets build the committed Dockerfiles and cannot reach the registries from the sandbox, so
  the pull-request CI run is their authoritative result.
- Not run locally: `make lint`, `make ci` and the Docker test suites. The bundle is planning
  only, and the only code-adjacent change is the Dockerfile re-pins above; those suites run
  in the pull-request CI, which needs the `bun` service.
- `bun x markdownlint-cli` briefly rewrote `bun.lock` while resolving; it was restored with
  `git checkout bun.lock` and is not part of the commit.

## Counts

- Repository FRs: 23 (UT-FR-1 to UT-FR-23). Repository NFRs: 11 (UT-NFR-1 to UT-NFR-11).
- Stories: 4 (S20.1 to S20.4). Tasks: 22 (T20.1.1 to T20.4.4) plus consumer hand-offs.
- Effort: 8 engineer-days, equal to the org plan.

## Skill triage (plugin react-frontend-sdlc, 86 skills)

- `access-control-safety-testing`: NOT APPLICABLE. No access-control surface.
- `accessibility-audit`: NOT APPLICABLE. No UI change.
- `adding-ci-gates`: EXECUTE. lint-not-deployable and lint-renovate-preset are new gates; wired into
  lint with a fixture test each.
- `api-extractor-forgotten-export-resolution`: NOT APPLICABLE. No public API or export change.
- `architectural-reconciliation`: NOT APPLICABLE. No code to reconcile; architecture decisions are
  in architecture.md.
- `architecture`: NOT APPLICABLE. No src/ layering change.
- `aria-label-split-text-rendering`: NOT APPLICABLE. No component code changes.
- `auth-testing-with-seeded-tokens`: NOT APPLICABLE. No authentication surface.
- `barrel-export-validation-testing`: NOT APPLICABLE. No barrel or export change.
- `batch-implementation-triage`: NOT APPLICABLE. Issue is already triaged and scoped.
- `bats-fixture-full-validation`: EXECUTE. Fixtures for unsigned, tampered, wrong identity and wrong
  key are validated end to end, not by existence.
- `bats-test-workflow`: EXECUTE. Defines the Bats suites for the new scripts (positive, negative,
  edge).
- `bmad-autonomous-planning`: EXECUTE. Followed for the six-artifact chain; this bundle is its
  output.
- `bmad-fr-nfr-review-gate`: NOT APPLICABLE. Post-implementation gate; it runs on the implementation
  PR, not on this planning-only PR.
- `ci-infrastructure-failure-diagnosis`: NOT APPLICABLE. No infrastructure CI failure being
  diagnosed.
- `ci-infrastructure-refactoring`: NOT APPLICABLE. Planning-only pass; no CI refactor is in scope.
- `ci-single-check-validation`: NOT APPLICABLE. No red check to isolate.
- `ci-workflow`: EXECUTE. Planned local gates: prettier and markdownlint on the bundle,
  referenced-path check; full make ci belongs to implementation.
- `code-organization`: NOT APPLICABLE. No src/ placement; new files follow scripts/ci and tests/bats
  layout.
- `code-review`: NOT APPLICABLE. No PR review comments exist yet.
- `codeql-cache-corruption`: NOT APPLICABLE. No CodeQL cache issue in scope.
- `complexity-management`: NOT APPLICABLE. No TypeScript functions added.
- `compliance-drift-guard`: NOT APPLICABLE. No compliance ledger changes; provenance ledger of
  components is untouched.
- `configuration-management`: NOT APPLICABLE. No application configuration.
- `deferred-di-reflect-metadata-optimization`: NOT APPLICABLE. No DI code.
- `depcruise-rule-alternative-disjointness`: NOT APPLICABLE. No import-graph change.
- `dependency-cve-gate`: EXECUTE. The new pinned images (renovate validator) and actions must pass
  lint-vulns and the pinning policy; planned in T20.3.3.
- `dependency-upgrade-troubleshooting`: NOT APPLICABLE. No dependency upgrade in this planning pass.
- `docker-dev-rebuild-after-migration`: NOT APPLICABLE. No migration of the Docker dev stack.
- `documentation-creation`: NOT APPLICABLE. Not a new-project documentation suite; existing docs are
  edited (documentation-sync).
- `documentation-sync`: EXECUTE. Planned doc edits listed (CONSUMING.md, CONTRIBUTING.md, consumer
  docs contract test); no code changed.
- `editorconfig-cyrillic-triage`: NOT APPLICABLE. No Cyrillic or editorconfig change.
- `eslint-config-parity-check`: NOT APPLICABLE. No ESLint config change.
- `figma-design-check`: NOT APPLICABLE. No UI change; no design reference.
- `figma-design-review-before-code`: NOT APPLICABLE. No UI change; no design reference.
- `frontend-component-development`: NOT APPLICABLE. No frontend component or page work.
- `frontend-performance-accessibility`: NOT APPLICABLE. No UI change.
- `frontend-quality-workflow`: EXECUTE. markdownlint and prettier run on the bundle (results below).
- `frontend-testing-workflow`: NOT APPLICABLE. No frontend component or page work.
- `github-actions-workflow-authoring`: EXECUTE. Drives the autorelease, release-provenance and
  dry-run edits: SHA pins, job-scoped permissions, step order.
- `github-pr-merge-readiness-audit`: NOT APPLICABLE. Orchestrator pushes and merges serially; not
  this worker.
- `github-pr-workflow-approval-gate`: NOT APPLICABLE. Orchestrator pushes and merges serially; not
  this worker.
- `graphql-api-hardening`: NOT APPLICABLE. No GraphQL surface in this repository.
- `host-stack-infrastructure`: NOT APPLICABLE. No change to how browser suites run.
- `husky-pre-commit-bypass`: NOT APPLICABLE. Hooks are never bypassed; no bypass is planned.
- `integration-singleton-isolation`: NOT APPLICABLE. No integration-test singleton or test code in
  src.
- `jest-dom-aria-assertion-pattern`: NOT APPLICABLE. No Jest-tested code is added.
- `jsdom-mui-mutation-traps`: NOT APPLICABLE. No TypeScript logic added; shell scripts are covered
  by Bats, not Stryker.
- `lint-rule-pattern-verification`: NOT APPLICABLE. No lint rule added.
- `load-testing`: NOT APPLICABLE. A library has no runtime to load-test (strategy section 5).
- `make-target-maintenance`: EXECUTE. New targets sign-release, verify-release, lint-not-deployable,
  lint-renovate-preset need coverage-tsv rows and doc coverage.
- `mui-autocomplete-freesolo-ghost-text`: NOT APPLICABLE. No component code changes.
- `mutation-gate-barrel-leaf-extraction`: NOT APPLICABLE. No TypeScript logic added; shell scripts
  are covered by Bats, not Stryker.
- `mutation-shard-capacity-growth`: NOT APPLICABLE. No TypeScript logic added; shell scripts are
  covered by Bats, not Stryker.
- `mutation-test-barrel-import-trap`: NOT APPLICABLE. No TypeScript logic added; shell scripts are
  covered by Bats, not Stryker.
- `mutation-testing-stryker-gotchas`: NOT APPLICABLE. No TypeScript logic added; shell scripts are
  covered by Bats, not Stryker.
- `observability-instrumentation`: NOT APPLICABLE. A library has no runtime telemetry; no /metrics
  (architecture section 7).
- `parser-library-preference`: EXECUTE. Verifier parses JSON with jq, never grep or sed; renovate
  preset is JSON validated by its tool.
- `performance-budget-calibration`: NOT APPLICABLE. No runtime or bundle change; the tarball content
  is untouched.
- `playwright-mobile-device-lane`: NOT APPLICABLE. No browser surface changes.
- `playwright-visual-baseline-grep-title`: NOT APPLICABLE. No browser surface changes.
- `pr-batch-merge-validation`: NOT APPLICABLE. Single epic, no batch merge.
- `qlty-eslint-runtime-mismatch`: NOT APPLICABLE. Not part of this change; the planned scripts are
  covered by existing qlty plugins unchanged.
- `qlty-local-check-ts-sandbox-false-positive`: NOT APPLICABLE. Not part of this change; the planned
  scripts are covered by existing qlty plugins unchanged.
- `qlty-transient-build-error`: NOT APPLICABLE. Not part of this change; the planned scripts are
  covered by existing qlty plugins unchanged.
- `quality-standards`: EXECUTE. Gate list consulted: lint-md, format-check, lint-ci-paths, Bats,
  coverage; planned changes keep thresholds.
- `rca-component-structuring`: NOT APPLICABLE. No rust-code-analysis scope change.
- `react-ref-callback-cleanup`: NOT APPLICABLE. No React code changes.
- `retriggering-ai-reviews`: NOT APPLICABLE. No AI review run yet in this planning pass.
- `review-thread-resolution-workflow`: NOT APPLICABLE. No review threads exist on this planning PR
  yet.
- `rsbuild-dev-server-containerized-ci`: NOT APPLICABLE. No dev server change.
- `shared-module-extraction`: NOT APPLICABLE. No shared TypeScript module extraction.
- `shell-command-verification-robustness`: EXECUTE. The verifier and signer scripts must fail
  closed; no pipe that masks a cosign failure.
- `storybook-controlled-components`: NOT APPLICABLE. No component or story changes in this epic.
- `storybook-dev-host-launch`: NOT APPLICABLE. No component or story changes in this epic.
- `storybook-dev-server-visual-test-staleness`: NOT APPLICABLE. No component or story changes in
  this epic.
- `storybook-figma-audit`: NOT APPLICABLE. No component or story changes in this epic.
- `storybook-file-pattern-sync`: NOT APPLICABLE. No component or story changes in this epic.
- `storybook-story-authoring`: NOT APPLICABLE. No component or story changes in this epic.
- `storybook-visual-state-nested-props`: NOT APPLICABLE. No component or story changes in this epic.
- `stryker-mutation-timeout-regression-alarm`: NOT APPLICABLE. No TypeScript logic added; shell
  scripts are covered by Bats, not Stryker.
- `test-discovery-contract`: NOT APPLICABLE. No new Jest test file layout; Bats files sit in
  tests/bats as required.
- `test-naming-and-fixture-clarity`: EXECUTE. Fixture names state what they hold (unsigned,
  tampered, wrong-key).
- `testing-workflow`: NOT APPLICABLE. Implementation-stage test execution; planning only here, Bats
  plan is in T20.1.8.
- `two-colour-focus-ring`: NOT APPLICABLE. No UI change.
- `uri-path-validation-normalization`: NOT APPLICABLE. No request-URI or file-allow-list code; the
  not-deployable check matches fixed names.

## Artifact sha256 (run-summary.md excluded, it cannot hash itself)

- `research.md`: `dbeb4fccee484d23abedf6d6b6fc0d012c583406a4d10b37f6b90700b90fac8a`
- `brief.md`: `1237f7e40cb5cb6c1e453260c7af4a980f74278c67894206ce47ee12452707c3`
- `prd.md`: `079603b597da02dc2f96d33f76a9187dfb5448763f52cd374bea1ad9d4dccb92`
- `architecture.md`: `6dd8c2ebf8befb59b4eb883cf307c8541ef9b049efacbea64d2424042a68993f`
- `epics-stories.md`: `ff7dfdb18fddd2a45c807a2a8a7173d9dc62db8fa748b5d36f5b666d35e47be7`
- `readiness.md`: `a0166ca4638599205d072e6895fb24d137f6132480364714e66e8324e644692b`
