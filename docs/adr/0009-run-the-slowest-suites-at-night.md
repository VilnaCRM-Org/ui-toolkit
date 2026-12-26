# 0009 — Run the slowest suites at night

- Status: accepted
- Date: 2026-12-26

## Context and problem statement

The organisation may run 20 jobs at a time, for all repositories together. One pull request here
used 53 jobs and 283 machine minutes, so checks waited much longer than they ran. The owner asked
for faster changes
([bootstrap-infrastructure#949](https://github.com/VilnaCRM-Org/bootstrap-infrastructure/issues/949)).

## Considered options

- Keep every suite on every pull request.
- Lower thresholds or test less.
- Move the slowest suites to the night, and join the short jobs.

## Decision outcome

Move and join. This changes one point of
[ADR 0003](0003-sharded-mutation-testing-with-a-fail-closed-merge.md): the sharded mutation gate
runs at night, not on pull requests. Its shards, its threshold and its fail-closed merge stay.

- `nightly.yml` runs mutation testing and the memory-leak suite on `main` at 00:00 UTC, and by hand.
  It skips a commit that already has a green run, unless an issue is open.
- A red night opens one issue with the label `nightly-failure`. The next green night closes it.
- The browser suites (Lighthouse, e2e, visual, accessibility, Storybook interactions) start when a
  pull request is ready, not on a draft.
- Short checks are steps of `static`, `unit` and the CVE scan. No check was dropped.
- The Bats suite stays on every pull request. It takes about 70 seconds in `static`, and it guards
  the release signing.

## Consequences

- A weak test or a memory leak can reach `main`, and a release, and is found the next morning. Run
  `make test-mutation` before you push a change to component logic.
- No browser suite is a required check, and the required ones are already green when a draft becomes
  ready. So wait for the browser suites before you merge, and do not use auto-merge. Making them
  required needs jobs that fail on a draft instead of being skipped.
- No threshold, baseline or suite changed, only the time of the run.
- `static` needs more steps to finish, so its log is where to look for the failing check.
