# Welcome to contributing guide

Thank you for investing your time in contributing to our project!

Read our [Code of Conduct](CODE_OF_CONDUCT.md) to keep our community approachable and
respectable.

In this guide you will
get an overview of the contribution
workflow from opening an issue, creating a PR, reviewing, and merging the PR.

Use the table of contents icon on the top left corner
of this document to get to a specific section of this guide quickly.

## New contributor guide

To get an overview of the project,
read the [README](README.md). Here are some resources
to help you get started with open source contributions:

- [Finding ways to contribute to open source on GitHub](https://docs.github.com/en/get-started/exploring-projects-on-github/finding-ways-to-contribute-to-open-source-on-github)
- [Set up Git](https://docs.github.com/en/get-started/quickstart/set-up-git)
- [GitHub flow](https://docs.github.com/en/get-started/quickstart/github-flow)
- [Collaborating with pull requests](https://docs.github.com/en/github/collaborating-with-pull-requests)

### Issues

#### Create a new issue

If you spot a problem with this toolkit,
[search if an issue already exists](https://docs.github.com/en/github/searching-for-information-on-github/searching-on-github/searching-issues-and-pull-requests#search-by-the-title-body-or-comments).
If a related issue doesn't exist, open a new issue in the repository that hosts this project.

#### Solve an issue

Scan through the repository's existing issues to find one that interests you.
You can narrow down the search using `labels` as filters.
As a general rule, we don’t assign issues to anyone.
If you find an issue to work on, you are welcome to open a PR with a fix.

### Make Changes

#### Make changes locally

1. Fork the repository.

- Using GitHub Desktop:
  - [Getting started with GitHub Desktop](https://docs.github.com/en/desktop/installing-and-configuring-github-desktop/getting-started-with-github-desktop)
    will guide you through setting up Desktop.
  - Once Desktop is set up, you can use
    it to [fork the repo](https://docs.github.com/en/desktop/contributing-and-collaborating-using-github-desktop/cloning-and-forking-repositories-from-github-desktop)!

- Using the command line:
  - [Fork the repo](https://docs.github.com/en/github/getting-started-with-github/fork-a-repo#fork-an-example-repository)
    so that you can make your changes without affecting the original project until
    you're ready to merge them.

1. Install or update to **Docker** and **Docker Compose**. For more information, see [the README](README.md).

2. Create a working branch and start with your changes!

When you add or change a public Make target:

- keep `tests/bats/make-target-coverage.tsv` in sync with the current Makefile target list
- add or update Bats coverage for uncovered shell flows, or record the PR workflow that already
  exercises the target end to end

### Prove it green before you push: `make ci` and `make verify`

The merge bar is defined once, in the `Makefile`. Two aggregate targets replay it locally:

```bash
make ci       # fast pre-push set: lint, build, test-unit, test-integration, test-bats
make verify   # the whole merge bar: make ci plus test-mutation, test-e2e, test-visual,
              # test-memory-leak, lighthouse-desktop, and lighthouse-mobile
```

Run `make ci` before every push. Run `make verify` when you want the same proof a merge
requires — a clean checkout with Docker goes from clone to fully-proven green with
`make install && make verify`.

Both targets run their gates in the listed order, stop at the first failure, exit non-zero,
and finish with a summary table of `gate → pass / FAIL / skipped`, so a partial run can never
be mistaken for a green one:

| Gate               | Status    |
| ------------------ | --------- |
| `lint`             | `pass`    |
| `build`            | `pass`    |
| `test-unit`        | `FAIL`    |
| `test-integration` | `skipped` |

The gate sets live in the `CI_GATES` and `VERIFY_GATES` variables at the top of the `Makefile`.
The workflows do not call `make ci` or `make verify`; each job invokes the same underlying gate
targets directly, alongside its own setup and teardown steps. Editing a gate set therefore does
not reconfigure CI — the two definitions are held together by a test instead. When you add a
gate to a pull-request workflow, add it to `VERIFY_GATES` in the same change:
`tests/bats/aggregate_gate_targets.bats` compares every `run: make …` line in
`.github/workflows/` against the transitive dependency graph of `verify` and fails when a
workflow runs a gate `make verify` cannot reach. Environment plumbing (`make start-bun`,
`make down`, `make copy-coverage`, and the mutation report-shuffling targets) is exempt — those
prove nothing on their own — and the sharded CI mutation targets map onto the single
`test-mutation` gate that `make verify` runs.

### Dependency version ranges

Every entry in `dependencies` and `devDependencies` of the root `package.json`
must use a caret (`^`) version range.

Non-semver specifiers (git, file, workspace, link, npm, url, and github
shorthand) and dist-tags such as `latest` are exempt and may stay as-is.
The `packageManager` field and the package's own `version` are not
dependencies and are unaffected. `peerDependencies` and
`optionalDependencies` are out of scope.

This is enforced by `make lint-dep-ranges`, which runs
`scripts/ci/check-dependency-ranges.ts`:

```bash
make lint-dep-ranges
```

The static testing workflow runs it on every pull request, and the policy is
unit-tested in `tests/unit/dependency-range-policy.test.ts`.

### Test directory layout

All test files live under the root `tests/` tree — never under `src/`. Each test type has its
own subdirectory:

- `tests/unit` — Jest unit and component tests (`*.test.ts`, `*.test.tsx`, `*.spec.js`)
- `tests/integration` — Jest composition tests across components
- `tests/e2e` — Playwright end-to-end specs run against Storybook
- `tests/a11y` — the shared axe-core configuration, the jest-axe helper, and the Playwright
  story-scan and keyboard specs behind `make test-a11y` (see
  `docs/accessibility/acceptance-standard.md`)
- `tests/storybook` — the Storybook interaction (play function) registry and its docs
- `tests/visual` — Playwright visual-regression specs and their snapshots (regenerate baselines
  only through `make test-visual-update`; see `tests/visual/README.md`)
- `tests/load` — rationale for the deliberately omitted load tier (see its `README.md`)
- `tests/memory-leak` — Memlab leak scenarios
- `tests/bats` — Bats coverage for Makefile and CI shell flows

`make lint-test-structure` enforces this layout: it fails when any `*.test.*` or `*.spec.*` file
lives outside the root `tests/` tree. The check runs on every pull request through the static
testing workflow, so a misplaced test file fails CI.

### Component prop contract

Every component exported from `src/components/index.ts` uses one of two prop-surface shapes, and
its `types.ts` makes the choice visible:

- **MUI pass-through** — the props interface extends the wrapped MUI primitive's props
  (`UiButtonProps extends ButtonProps`, `UiInputProps` from `TextFieldProps`) and the component
  forwards the rest to that primitive. Use it when the component is a styled MUI primitive and
  consumers legitimately need the primitive's whole API.
- **Narrow contract** — the props interface lists exactly the supported props (`UiCheckboxProps`,
  `UiLinkProps`, `UiTooltipProps`). Use it when the component composes several primitives, or
  when forwarding arbitrary MUI props would let a consumer break its accessibility contract.

Both shapes honour the shared baseline where it applies: `sx` on the root element, `disabled`,
`error`, and `onChange` carrying the DOM event of the underlying control. A narrow `types.ts`
states its supported baseline and its exceptions in a "Shared contract support" header (see
`src/components/ui-checkbox/types.ts`); a pass-through interface inherits them from MUI.

### Storybook coverage

Every module exported from `src/components/index.ts` ships at least one `*.stories.tsx` (or
`.mdx`) page, and no story exists for a module the barrel does not export;
`tests/unit/story-coverage.test.ts` fails on either regression. A new story also needs its entry in
`tests/visual/stories.json` and a committed baseline (see `tests/visual/README.md`).

### Lighthouse gate

`make lighthouse-desktop` and `make lighthouse-mobile` audit one story per Storybook title. The set
is derived from `storybook-static/index.json` by `scripts/ci/lighthouse-policy.js` rather than
hand-picked, so a new component is audited the moment it has a story. The performance category is
a hard floor on both form factors: 0.9 on desktop (every component scores 0.93–0.98) and 0.4 on
mobile (components score 0.52–0.71 under simulated 4G, which is Storybook's own preview bundle, so
the mobile floor is a regression tripwire rather than a target). Every title is held to the same
floor through a per-story assertion matrix, with two title-driven shapes: an icon-only component
(`TITLES_WITHOUT_LARGEST_CONTENTFUL_PAINT`) paints no LCP candidate, so Lighthouse cannot score
its category and the floor applies to each paint metric it can score (FCP, Speed Index, CLS)
instead; a showcase board (`CATALOGUE_TITLES`) mounts the whole catalogue on one page, so its
score is reported as a warning. Skeleton titles (`TITLES_WITHOUT_CONTENTFUL_PAINT`) paint nothing
Lighthouse counts as content and abort the run, so they are the one skip-list; every list is
checked against the live index and a stale entry fails the config. `LHCI_SHARD=<index>/<count>`
slices the story list; the performance workflow builds Storybook once, shares it as an artifact,
and fans the audit out over three shards per form factor. When no `storybook-static/` is present
the targets build it themselves.

### Accessibility gate

`make test-a11y` runs the axe-core gates: the scoped jest-axe suites in jsdom, then a
`@axe-core/playwright` scan of every story iframe in `tests/visual/stories.json` plus the
keyboard/focus spec, on chromium. The conformance target, the in-scope rules, the two documented
carve-outs, and the exception process live in `docs/accessibility/acceptance-standard.md`; every
component and story must pass it before it merges.

### CI gate integrity (fail-closed)

A gate that passes without running is worse than no gate: it manufactures confidence. The
memory-leak gate proved this — a rename left the Makefile and its workflow pointing at
`tests/memory-leak/runMemlabTests.js`, so for weeks the job reported success having executed
nothing.

Three rules follow from that, and all three are enforced:

1. **No input-detection skips in workflows.** A step never asks whether its inputs exist; a missing
   input must turn a job red, never green, and there is no "bootstrap PR" escape hatch any more.
   The `if:` conditions that remain are the ones that make failures _more_ visible or are unrelated
   to gating: `always()` on teardown and artifact upload, `!cancelled()` so the mutation merge gate
   still runs (and fails) when a shard dies, an explicit shard-result assertion, and fork guards on
   the two jobs that need a write token.
2. **No vacuous passes.** Jest runs without `--passWithNoTests`, Playwright without
   `--pass-with-no-tests`, `make lint-next` fails when it finds nothing to lint, and the memlab
   runner fails when its scenario directory is empty or when a scenario reports a leak.
3. **No dead references.** `make lint-ci-paths` extracts every repository-relative path named by
   the `Makefile` and by `.github/workflows/*.yml` and fails when one of them does not exist:

   ```bash
   make lint-ci-paths
   ```

   It ignores interpolations (`$(VAR)`, `${{ ctx }}`), globs, comments and generated output
   directories, because those cannot be resolved statically or are absent from a fresh checkout.
   The gate runs inside `make lint` and as its own step in the static testing workflow, and its
   behaviour is pinned by `tests/bats/ci_referenced_paths.bats`.

### Complexity metrics gate

`make lint-metrics` runs a complexity analysis over the `src/` scope using a pinned
`rust-code-analysis-cli` instance inside the project's `rca` Docker service. The policy is
committed at `config/metrics-policy.json` with thresholds validated by
`config/metrics-policy.schema.json`. No additional setup beyond the repository's existing
Docker workflow is required.

Run the check locally before pushing:

```bash
make lint-metrics
```

**No suppression file is allowed.** There is no baseline or suppression mechanism — every file
in `src/` must comply with the committed policy thresholds.

When the gate finds violations it prints a findings table, one row per breach:

| FILE | SUBJECT | LINE | METRIC | VALUE | THRESHOLD |
| ---- | ------- | ---- | ------ | ----- | --------- |

Each row names the file, the function or closure that violated the limit, the start line, the
metric name (`cyclomatic_max`, `sloc_function_max`, …), the measured value, and the policy
threshold.

**Remediating common violations:**

- **Over-complex functions (`cyclomatic_max`, `cognitive_max`)** — extract helper functions,
  reduce branching, or refactor deeply nested logic into smaller well-named functions.
- **Oversized files (`sloc_file_max`, `lloc_file_max`, `ploc_file_max`)** — split large files into focused
  modules; move unrelated utilities to a separate file.
- **Too many closures (`nom_closures_file_max`)** — lift inline closures into named functions
  or move them to a shared utility module.

On a passing run the script prints a measured-metric summary table with the header
`| METRIC | VALUE | LIMIT |` so you can see the current headroom against each threshold.

**Out of scope:** IDE/editor integration is explicitly out of scope for this gate. Run
`make lint-metrics` from the command line or rely on CI — there is no language-server
plugin.

### File and directory naming

All files and directories in this repository use lowercase kebab-case. This applies to every
source file, component directory, and test file — for example:

- `src/components/ui-button/index.tsx` — component directory and its barrel
- `src/components/ui-card-item/card-content.tsx` — nested component file
- `tests/unit/ui-button.test.tsx` — unit test file
- `tests/integration/components/auth-skeleton.integration.test.tsx` — integration test file
- `tests/e2e/back-to-main.spec.ts` — e2e spec file

React **export identifiers** remain PascalCase (`export const UiButton`,
`export const AuthSkeleton`) because that is the React component naming convention; only the
file and directory _paths_ are kebab-case. The public component API is unchanged.

This convention is enforced by `make lint-deps` via three `error`-severity rules:
`no-uppercase-paths` (any uppercase character in a governed `src/` path), `component-name-kebab-case`
(top-level `src/components/` directory names), and `test-name-kebab-case`
(`tests/{unit,integration,e2e,visual}/` paths). Any violation causes the gate to exit non-zero
and print the offending path and rule name. See
[Dependency graph hygiene](#dependency-graph-hygiene-dependency-cruiser) for how to run the gate
locally and interpret its output.

When renaming an existing file or directory to fix a naming violation, use `git mv` instead of a
plain filesystem rename so that git preserves the file history.

### Dependency graph hygiene (dependency-cruiser)

The `src/` dependency graph is gated by
[dependency-cruiser](https://github.com/sverweij/dependency-cruiser). The gate is
zero-tolerance: there is no `depcruise-baseline` file, so every violation surfaces on every run
and must be fixed in code, never suppressed.

It enforces (all `error`-severity rules, so they fail the gate):

- **No circular dependencies** (`no-circular`) — import cycles within `src/`.
- **No orphan modules** (`no-orphans`) — modules nothing imports (type declarations, stories,
  `fonts.css`, and the entry barrels are allowlisted).
- **Public-API / barrel discipline** (`components-public-api`) — a component is imported only
  through its `index.ts`/`index.tsx` barrel at runtime, never by reaching into another
  component's internals.
- **`src/` must not depend on `tests/`** (`src-not-to-tests`, `not-to-spec`) — tests import
  source, never the reverse.
- **No production import of stories or dev dependencies** (`no-prod-import-of-stories`,
  `not-to-dev-dep`) — `*.stories.tsx` and dev-only packages (jest, storybook, webpack, …) stay
  out of shipped code.
- **Type-only discipline** (`type-files-imported-as-type-only`, `type-files-no-runtime-imports`)
  — `*.d.ts`/`types.ts` modules are imported with `import type` and themselves import only types.

#### How it complements ESLint

dependency-cruiser fills the gap ESLint leaves rather than duplicating it. `eslint-plugin-import`
is active for `import/order` and `no-extraneous-dependencies`, but `import/no-cycle` is **not**
enabled for source — so `no-circular` is a genuine, non-redundant addition. The gate owns cycle,
orphan, boundary, barrel, and type-only discipline; it does not re-run the existing ESLint checks.

#### Running it locally

```bash
make lint-deps
```

No extra setup is required beyond the existing docker-compose `bun` workflow — `make start`
brings the service up and the target runs inside it. The check is also part of the aggregate
`make lint` chain and runs on every pull request through the dedicated `dependency-cruiser`
workflow:

```bash
lint: lint-next lint-tsc lint-md format-check lint-dep-ranges lint-test-structure lint-deps
```

#### CI enforcement and required status check

The dedicated `.github/workflows/dependency-cruiser.yml` workflow runs `make lint-deps` on
every pull request targeting `main` — the same command and the same committed
`.dependency-cruiser.js` policy as the local run, so local and CI always agree.

To block merges on policy violations, a repository maintainer must register it as a required
status check: **Settings → Branches → Branch protection rules → Require status checks to pass
before merging**. The check appears in the list after the workflow has run at least once on
`main`; select the entry whose name matches the workflow job exactly: `dependency-cruiser`.

Once enabled, any pull request that introduces a graph violation fails the check and cannot be
merged until the violation is fixed. The failure output names the offending file and the violated
rule, identical to what `make lint-deps` prints locally. The gate remains zero-tolerance:
no `depcruise-baseline` file exists to suppress findings.

#### Reading the output

The default `text` reporter prints one line per finding naming the offending file and the
violated rule, for all severities. Advisory `warn`/`info` findings (for example `peer-deps-used`
and `no-duplicate-dep-types`, expected for a peer-dependency library) stay visible alongside
`error` findings but do not fail the gate. A clean run prints nothing and exits `0`; any
`error`-severity finding exits non-zero.

Common fixes:

- **Cycle** (`no-circular`) — extract the shared code into its own module or invert the
  dependency; do not pull a sibling in through the top-level `@/components` barrel.
- **Orphan** (`no-orphans`) — wire the module into the entry barrel, or remove it if unused.
- **Leaked story / dev import** (`no-prod-import-of-stories`, `not-to-dev-dep`) — move the
  `*.stories.tsx` or dev-only import out of the production path.
- **Barrel breach** (`components-public-api`) — import the other component through its
  `index.tsx`/`index.ts` barrel instead of its internal files.

IDE/editor integration and visual/graph reporting (`dot`/`archi` output) are out of scope.

### CI speed and the mutation-testing gate

GitHub runs the pull-request workflows in parallel, so PR feedback is gated by the slowest single
job. Four things keep that fast without dropping or weakening any check — every gate still runs on
every PR.

**Cancel superseded runs.** Every workflow declares a `concurrency` group keyed on the workflow and
the PR (or ref) with `cancel-in-progress: true`, so pushing a new commit aborts the previous run for
that PR instead of letting it finish. The release workflows (`autorelease`, `autoprerelease`) use
`cancel-in-progress: false` so a half-finished release is never cancelled. Bun-only jobs start just
the `bun` service with `make start-bun` rather than `make start`, which also builds the Storybook and
Playwright images they do not need.

**Jest was loading every suite for every mutant.** A round-robin run took ~1h58m wall clock over
750 mutants (worst shard 72 min, best 23 — a 3.2x spread), because `stryker.config.mjs` had
`jest.enableFindRelatedTests: false`: Jest resolved and loaded all 63 test suites for each mutant
and only then filtered by `testNamePattern`, at ~15.8 s/mutant. That flag is now `true`, so each
mutant's Jest run is restricted to the suites that actually reach the mutated module.

Turning the flag on was not enough by itself: every unit test imported the public barrel
`'../../src/components'`, and in Jest's reverse dependency graph that import makes a test "related"
to every component, so it is reloaded for every mutant regardless. New component tests must
deep-import the component under test (e.g. `'../../src/components/ui-button'`), never the barrel.
Only the structural guards whose subject IS the public surface may import it;
`jest.mutation.config.ts` excludes those suites (`components-index`, `ui-core-contract`) from the
mutation tier via `testPathIgnorePatterns` — safe because they assert on export names and types,
never on rendered behaviour, so they kill zero mutants, which was checked against the baseline
report's `killedBy` data rather than assumed. They still run in the unit gate, and dropping a suite
from the mutation tier can only ever lower a score, never inflate one.

**A type-invalid mutant no longer survives as unkillable.** Stryker's TypeScript checker
(`checkers: ['typescript']`) now runs ahead of Jest, so a mutant that cannot compile is reported
`CompileError` and dropped from the score denominator instead of executing — `esbuild-jest` strips
types, so today such a mutant runs and survives every test. Two settings make it work and must not
be "cleaned up": `disableTypeChecks: false` (the default `true` writes `// @ts-nocheck` into every
sandbox file, turning the checker into a silent no-op) and `tsconfigFile: 'tsconfig.stryker.json'`
(the root `tsconfig` also pulls in tests, scripts and `.storybook`; narrowing to `src/**` is what
keeps the per-mutant check affordable).

**Sharding is bin-packed by file size, not round-robin.** A sharded run costs whatever its slowest
shard costs, and round-robin left the worst shard carrying 3.2x the best (72 min against 23).
`mutation-testing.yml` fans `make test-mutation-shard` across a 6-way matrix whose slices are
balanced by file weight rather than file count. `scripts/ci/mutation-scope.mjs` is now the single
source of truth for the mutated file set: `stryker.config.mjs` and `stryker.shard.config.mjs` both
derive from it, so the two can no longer drift apart and silently drop mutants from the merged
score. Each shard uploads a per-shard JSON report. A final `merge and enforce gate` job runs
`make merge-mutation-reports`, which unions the shard reports and re-enforces the **unchanged**
Stryker `break` threshold (`stryker.config.mjs` — `break: 100`) over the whole set, computing the
mutation score exactly as an unsharded run would. Sharding by file is score-preserving: a
mutant's related-test set is derived from the mutated file, so it is identical no matter which
shard owns that file — sharding partitions the work without changing any mutant's verdict. A
missing shard report makes the
merge fail (it never passes the gate vacuously). The merge math is unit-tested in
`tests/unit/mutation-report.test.ts`, and the runner settings above are pinned by
`tests/unit/mutation-runner-scope.test.ts`. Both jobs carry `timeout-minutes` as a regression
tripwire, so a silent return to full-suite reloading fails the job instead of quietly burning
runner time.

Run it locally either way:

```bash
make test-mutation                                   # full, gated, single-process run
# or reproduce the sharded CI flow against a running bun service:
make start-bun
make test-mutation-shard MUTATION_SHARD_TOTAL=6 MUTATION_SHARD_INDEX=0   # repeat for 1..5
make merge-mutation-reports MUTATION_SHARD_TOTAL=6
```

**Required status checks.** When mutation testing is a required check, the gate is now the
`merge and enforce gate` job (the old single `mutation-testing` check no longer exists). A maintainer
must update **Settings → Branches → Branch protection rules** to require that job, plus the parallel
Lighthouse matrix jobs (`lighthouse desktop` / `lighthouse mobile`), so branch protection points at
jobs that actually run. The merge job runs `if: ${{ !cancelled() }}` and fails closed if any shard
did not succeed (a skipped required check would otherwise count as a pass), so requiring just
`merge and enforce gate` is sufficient — a crashed shard turns the gate red rather than bypassing it.

### Commit your update

Commit the changes once you are happy with them.
Don't forget to self-review to speed up the review process :zap:.

Our commits are based on [Conventional Commits](https://www.conventionalcommits.org/en/v1.0.0/)

#### Commit header format

The published version is generated from these headers: `autorelease.yml` feeds the commits merged
into `main` to `TriPSs/conventional-changelog-action`, which decides the semver bump and writes
`CHANGELOG.md`. A malformed header is therefore not a style problem — the action cannot parse it,
silently discards it, and the change ships under the wrong version or under none at all.
`commitlint.config.js` is the contract, and every header must match `<type>(#<issue>): <subject>`:

- **type** — one of `build`, `chore`, `ci`, `docs`, `feat`, `fix`, `perf`, `refactor`, `revert`,
  `style`, `test`. Only `feat` raises the minor version; the rest stay a patch.
- **scope** — the issue the change closes: `#87`, or `#24,#25` when one change closes several
  stories. `deps` and `deps-dev` are reserved for Dependabot, which has no issue to cite.
- **subject** — lower case, no trailing period. The whole header stays within 100 characters.

Headers that pass:

```bash
git commit -m "feat(#87): enforce the commit convention in CI"
git commit -m "fix(#74): guard against a nullish image source"
git commit -m "feat(#24,#25): add the skeleton parity baseline"
```

Headers that fail: `Fix button` (no type, no scope), `feat: add a gate` (no issue),
`feat(release): ship a tarball` (the scope is not an issue), `feat(#87): Add A Gate` (title case).

The only exempt messages are the ones no contributor can rewrite: merge and revert commits, the
`chore(release):` commit the release action makes, and the `Optimised images with
calibre/image-actions` commit that `image-optimization.yml` pushes onto pull request branches.

#### Breaking changes and the version bump

Mark a breaking change in the header **and** in the body. The `!` marker documents it for readers;
the `BREAKING CHANGE:` footer is what the release action turns into a major bump:

```bash
git commit -m "feat(#87)!: drop the legacy entry point" \
  -m "BREAKING CHANGE: consumers must now import styles from @vilnacrm/ui-toolkit/styles.css."
```

Leaving the footer out ships a breaking change as a patch — the exact failure this convention
exists to prevent.

#### How the convention is enforced

Two layers run the same `commitlint.config.js`:

- **Locally.** `bun install` runs the `prepare` script, which installs Husky 9 and activates the
  committed `.husky/commit-msg` hook; it rejects a bad header before the commit exists. Use
  `make git-hooks-install` to (re)install the hooks on their own. Both run on the host rather than
  in Docker, because git hooks live in your clone and the `bun` image is built without `.git`.
- **In CI.** The `commit convention` workflow lints every commit the pull request adds, and the
  pull request **title**. Merges here are squash-only, so the title becomes the commit header on
  `main` — it is release-driving input, and the job re-runs whenever the title is edited. The
  title is linted with the `(#<number>)` suffix GitHub appends at merge, so the 100-character
  limit applies to the header that actually lands. The workflow deliberately has no `branches:`
  filter, so it also covers pull requests stacked onto other feature branches, and it has no
  bootstrap-skip guard: deleting `package.json` turns it red rather than green.

Check your work before pushing:

```bash
bun x commitlint --from origin/main --to HEAD --verbose
bun x commitlint --last
```

As with the mutation gate, a maintainer must add the `commitlint` job under
**Settings → Branches → Branch protection rules** for it to block a merge; until then it reports
without gating.

### Docker base-image policy (Alpine)

Every Dockerfile must use an Alpine-based image wherever an Alpine variant exists, for a
smaller image and reduced attack surface.

This is enforced by `scripts/ci/alpine_base_guard.sh scan`, run by the `alpine base guard`
workflow on PRs to `main`. Run it locally before pushing:

```bash
bash scripts/ci/alpine_base_guard.sh scan
```

The guard checks every `Dockerfile`, `Dockerfile.<suffix>`, `<prefix>.Dockerfile`,
`Containerfile`, and `Containerfile.<suffix>` in the repo. A base counts as Alpine when its tag
or final repository segment says so (e.g. `oven/bun:1.3.14-alpine`, `alpine:3.19`); an
Alpine-based image that does not advertise this in its name (e.g. `alpine/git`) still needs an
exception.

Exceptions (default-deny): when no Alpine variant is usable, add an inline
`# alpine-exception: <reason>` comment to the Dockerfile (a reason is required), or apply the
`docker-alpine-exception` PR label for emergencies. The marker is file-scoped — one marker
waives every non-Alpine base in that file — so scrutinise multi-stage Dockerfiles carrying one.

Current documented exception: `Dockerfile.playwright` — the official Playwright browser base
is glibc-only, with no Alpine/musl variant published.

### Supply-chain pinning and inventory

Everything the CI executes is pinned to an immutable reference, and everything shipped is
inventoried.

- **Actions.** Every `uses:` in `.github/workflows/` is pinned to a full commit SHA with a
  trailing `# v<semver>` comment. A mutable tag can be retargeted at attacker-controlled code
  that then runs with the job's token. `zizmor` (a qlty plugin) reports `unpinned-uses`.
- **Base images.** Every `FROM` carries an `@sha256:` digest alongside its human-readable tag.
- **Token posture.** Every workflow declares a top-level `permissions:` block — `{}` unless the
  workflow genuinely needs more — so a job added later cannot silently inherit a broad token.
  Every job declares `timeout-minutes`, so a hung browser cannot burn the 6-hour default.
- **Freshness.** Dependabot watches three ecosystems (`npm`, `github-actions`, `docker`) weekly.
  npm version updates are grouped by dependency type; security updates stay ungrouped so each
  arrives as its own immediately reviewable pull request.
- **Inventory.** The `sbom` workflow publishes CycloneDX SBOMs as build artifacts:
  one for the repository's declared dependency set (read straight from `bun.lock`, so it covers
  runtime and development dependencies alike) and one per CI image, each scanned after its
  install step so it carries the fully resolved tree. Both run on every pull request to `main`
  and every push to `main`. `assert-sbom.sh` fails the job when a
  document is empty, malformed, or — for the package SBOM — carries fewer npm components than a
  fixed floor set well below the declared count, which is what a syft build that cannot read
  `bun.lock` produces.
  The `OSSF Scorecard` workflow publishes the repository's supply-chain score and uploads its
  findings to code scanning.
- **Secrets.** The `secret scanning` workflow runs gitleaks from a digest-pinned image against
  the committed `.gitleaks.toml`: `make lint-secrets` scans the working tree on every pull
  request together with the commits the pull request adds, and `make scan-secrets-history`
  walks the whole history weekly and on every push to `main`. Each run seeds a fake credential
  and fails unless the scanner reports it, so a broken scanner cannot pass green. `.env` is
  gitignored; keep local overrides there and never commit one.
- **CVEs.** The `dependency cve scanning` workflow runs trivy from a digest-pinned image.
  `make lint-vulns` fails a pull request on a fixable HIGH/CRITICAL advisory in the production
  dependency closure of `bun.lock`; `make scan-image-bun`, `make scan-image-playwright` and
  `make scan-image-rca` build each CI image and fail on a fixable HIGH/CRITICAL advisory in its
  OS packages. Both upload SARIF to code scanning. The full lockfile, dev tooling included, is
  audited weekly by `make report-dependency-audit`, which keeps one `dependency-audit` tracking
  issue current instead of turning unrelated pull requests red over a backlog no author caused.
  Fix a finding by upgrading the dependency or the base package (`bun why <package>` names the
  direct dependency); the gates have no ignore list.
- **Licences and IP.** The `licence and IP compliance` workflow packs the tarball and runs
  `make lint-licenses` against it; the release workflow runs the same target before it pushes the
  release commit, so a finding fails the release. `scripts/ci/check-licenses.ts` fails when the
  shipped `package.json` is not `CC0-1.0` or `LICENSE` is not its text, when a package the build
  bundles (read from the shipped source maps) or the production dependency closure carries a
  licence outside the allow-list in `scripts/ci/license-policy.ts`, when a bundled package has no
  entry in `build/THIRD-PARTY-NOTICES.txt` (written by the build), when a shipped font's embedded
  licence metadata is not OFL-1.1, and when a shipped text file names an internal-only URL or a
  proprietary marker. The same target then runs the gitleaks scanner over the unpacked tarball.

When you add a step that uses an action, resolve its SHA before committing. An
annotated tag points at a tag object rather than at the commit, so the reference has to be
dereferenced or the pin is invalid:

```bash
read -r object_type object_sha < <(
  gh api "repos/<owner>/<repo>/git/ref/tags/<tag>" --jq '.object.type + " " + .object.sha'
)
if [ "$object_type" = tag ]; then
  gh api "repos/<owner>/<repo>/git/tags/$object_sha" --jq '.object.sha'
else
  printf '%s\n' "$object_sha"
fi
```

### Release signing

A signed release carries a cosign signature with the organisation key, a keyless one and a build
provenance; [ADR 0008](docs/adr/0008-sign-releases-with-the-organisation-key-and-keylessly.md) says
why. `scripts/ci/release-signing-policy.sh` holds the signer identity, the asset names and the
cosign pin. [CONSUMING.md](CONSUMING.md#verifying-a-signed-release) is the consumer side.

| Target                      | Purpose                                                           |
| --------------------------- | ----------------------------------------------------------------- |
| `make sign-release`         | Signs the tarball in `RELEASE_DIR` both ways; for the release job |
| `make verify-release`       | Verifies the tarball in `RELEASE_DIR` with `config/cosign.pub`    |
| `make test-release-signing` | Rehearses both with a throwaway key; every pull request runs it   |

- The private key is a secret of the `publish` environment, which only `main` may use. Nobody needs
  it on a machine. `make sign-release` fails before it signs when the key or its password is empty,
  or when the key does not belong to `config/cosign.pub`.
- `SIGN_DRY_RUN` and `VERIFY_DRY_RUN` skip the keyless parts. The release workflow refuses them.
- To rotate the key, replace the two secrets and `config/cosign.pub` in one step, then replace the
  copy in `crm` and `website` in the pull request that pins the first release with the new key.
- When the release workflow stops, use "Re-run failed jobs". "Re-run all jobs" builds another release
  commit, which `main` rejects once the first one is pushed.
- A published release is immutable. When its signature is wrong, cut a new version.

### Shared bump rule

`make lint-renovate-preset` fails when `.github/renovate/ui-toolkit-consumer.json` could merge by
itself, offer an unsigned or prerelease version, or touch another dependency.
`make validate-renovate-preset` validates it with the pinned Renovate image (Docker, on the host);
the `renovate preset` workflow runs it when the preset changes.

### Never a deployable service

This repository is a library. The platform (`bootstrap-infrastructure`) deploys a repository that is
in its tenant catalog and holds `deploy/chart/release.yaml`. `make lint-not-deployable` fails when
this repository gains a `deploy/` directory, a chart file, a call of a platform service workflow, a
`packages: write` permission, a `ghcr.io` image of its own or an image push, or when Storybook
leaves GitHub Pages.
The other half, a repository without a chart is never discovered, belongs to the tests of
`bootstrap-infrastructure`.

### Architecture decision records

Load-bearing decisions — a runtime, a gate, a release channel, a licence, a public contract —
are recorded under [docs/adr/](docs/adr/) in the MADR shape;
[0000](docs/adr/0000-record-architecture-decisions.md) sets the rules. A pull request that
changes one of those decisions, or introduces a new one of the same weight, carries its ADR in
the same change: next free `NNNN`, kebab-case title, status `proposed` until merged, then
`accepted`. Supersede rather than edit; link both records. The files lint like any other
Markdown (`make lint-md`, `make format-check`).

### Branch protection rulesets

[.github/rulesets/](.github/rulesets/) is the reviewable copy of the protection on `main` and on
the release tags. `main.json` carries the required status checks the live configuration reports
(`gh api repos/VilnaCRM-Org/ui-toolkit/branches/main --jq .protection`), the Codecov
`codecov/patch` and `codecov/project` statuses (#103) that the next application adds, and the
admin bypass that configuration implies; `protect-release-tags.json` is the export of the live tag
ruleset. Change the file first, in a reviewed pull request, then apply it:

```bash
gh api -X POST repos/VilnaCRM-Org/ui-toolkit/rulesets --input .github/rulesets/main.json
```

(`-X PUT repos/VilnaCRM-Org/ui-toolkit/rulesets/<id>` updates an existing one; the id is in
`gh api repos/VilnaCRM-Org/ui-toolkit/rulesets`.) `main.json` lists the release GitHub App
(`vilnacrm-app`, App id 941231 from `gh api apps/vilnacrm-app`) as an `Integration` bypass actor;
without it the `autorelease` push of the version commit fails with `GH006` (#162). Required-check
names must match a job that runs on every pull request; a check that can be skipped counts as a
pass (see the mutation gate above).

### Pull Request

When you're finished with the changes, create a pull request, also known as a PR.

- Fill the "Ready for review" template so that we can
  review your PR. This template helps reviewers understand your changes as well
  as the purpose of your pull request.
- Don't forget to [link PR to issue](https://docs.github.com/en/issues/tracking-your-work-with-issues/linking-a-pull-request-to-an-issue)
  if you are solving one.
- Enable the checkbox to [allow maintainer edits](https://docs.github.com/en/github/collaborating-with-issues-and-pull-requests/allowing-changes-to-a-pull-request-branch-created-from-a-fork)
  so the branch can be updated for a merge. Once you submit your PR, our team member
  will review your proposal. We may ask questions or request additional information.
- We may ask for changes to be made before a PR can be merged, either using
  [suggested changes](https://docs.github.com/en/github/collaborating-with-issues-and-pull-requests/incorporating-feedback-in-your-pull-request)
  or pull request comments. You can apply suggested changes directly through the UI.
  You can make any other changes in your fork, then commit them to your branch.
- As you update your PR and apply changes, mark each conversation as
  [resolved](https://docs.github.com/en/github/collaborating-with-issues-and-pull-requests/commenting-on-a-pull-request#resolving-conversations).
- If you run into any merge issues, checkout this
  [git tutorial](https://github.com/skills/resolve-merge-conflicts) to help you
  resolve merge conflicts and other issues.

### Dockerfile build performance

If your change touches a Dockerfile or the gate's own config, CI rebuilds each
configured image, measures its size and build time, and runs `dive` plus
`hadolint` checks against per-image budgets. Budgets live in
`.github/dockerfile-perf.json`, and exceptions are granted via an inline
`# perf-exception[:gate]: <reason>` marker or a
`docker-perf-exception[:name]` PR label.

Current image matrix and thresholds:

- `toolkit` -> `Dockerfile` -> 1550 MiB budget with 10% tolerance
- `playwright` -> `Dockerfile.playwright` -> 1500 MiB budget with 15% tolerance

All three gates are evaluated for every configured image:

- final image size versus the configured budget and tolerance
- `dive --ci` layer-efficiency checks from `.dive-ci`
- `hadolint` warning-and-above checks from `.hadolint.yaml`

The known documented exception in this repo is `Dockerfile.playwright`, which
contains:

`# perf-exception:size,dive: glibc-only Playwright vendor base`

That exception keeps the Playwright runner measured and reported, but waives the
`size` and `dive` gates that its glibc-only vendor base makes unavoidable: the
image is far larger than any musl base and, at >99% layer efficiency, still
trips dive's absolute wasted-bytes gate purely on scale. `hadolint` stays
enforced, and other images are unaffected. Prefer the inline marker over PR
labels because it documents the reason next to the Dockerfile. Use
`docker-perf-exception` only when every image in the PR needs the waiver, or
`docker-perf-exception:<name>` when only one configured image should be waived;
a PR label grants a blanket waiver and widens any inline marker, so it waives
every gate even when the Dockerfile documents a narrower exception.

### Your PR is merged

Congratulations :tada::tada: Our team thanks you :sparkles:.

Now that you are part of the ui-toolkit community.
