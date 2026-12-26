#!/usr/bin/env bats

# The suites that left the pull request (ADR 0009): they must still run, and a red night must be seen.

load './test_helper.bash'

WORKFLOWS="$PROJECT_ROOT/.github/workflows"
NIGHTLY="$WORKFLOWS/nightly.yml"

setup() {
  setup_makefile_test_env
  export RUN_URL=https://example.test/run/1
  cat > "$STUB_BIN_DIR/gh" <<'EOF'
#!/usr/bin/env bash
printf 'gh %s\n' "$*" >> "${COMMAND_LOG:?}"
case "$1 $2" in
  'issue list') [ "${!#}" = length ] && printf '%s\n' "${FAKE_RED:-0}" || printf '%s\n' "${FAKE_OPEN_ISSUE:-}" ;;
  api\ *) printf '%s\n' "${FAKE_GREEN_RUNS:?}" ;;
esac
EOF
  chmod +x "$STUB_BIN_DIR/gh"
}

# needs <run output> <shard> <merge> <memory>
needs() {
  jq -n --arg run "$1" --arg shard "$2" --arg merge "$3" --arg memory "$4" '{
    changes: {result: "success", outputs: {run: $run}}, shard: {result: $shard},
    merge: {result: $merge}, "memory-leak-testing": {result: $memory}}'
}

report() {
  NEEDS="$1" COMMAND_LOG="$COMMAND_LOG" PATH="$STUB_BIN_DIR:$PATH" \
    run bash "$PROJECT_ROOT/scripts/ci/report-nightly.sh"
  [ "$status" -eq 0 ]
}

job() {
  awk -v job="  $1:" '$0 == job { on = 1; print; next } on && /^  [a-z-]+:$/ { exit } on' "$NIGHTLY"
}

@test "a red night opens one issue that names the job and links the run" {
  report "$(needs true failure failure success)"
  assert_log_contains 'gh issue create --label nightly-failure'
  assert_log_contains '- shard: failure'
  assert_log_contains "$RUN_URL"
  assert_log_not_contains 'memory-leak-testing'
}

@test "a second red night comments on the open issue" {
  FAKE_OPEN_ISSUE=7 report "$(needs true success success failure)"
  assert_log_contains 'gh issue comment 7'
  assert_log_not_contains 'gh issue create'
}

@test "a cancelled or skipped job is not a green night" {
  local result
  for result in cancelled skipped; do
    : > "$COMMAND_LOG"
    FAKE_OPEN_ISSUE=7 report "$(needs true success "$result" success)"
    assert_log_contains "- merge: $result"
    assert_log_not_contains 'gh issue close'
  done
}

@test "a failed look for changes is reported" {
  report "$(needs '' skipped skipped skipped | jq '.changes.result = "failure"')"
  assert_log_contains '- changes: failure'
}

@test "the next green night closes the issue, and says nothing when none is open" {
  FAKE_OPEN_ISSUE=7 report "$(needs true success success success)"
  assert_log_contains 'gh issue close 7'
  : > "$COMMAND_LOG"
  report "$(needs true success success success)"
  assert_log_not_contains 'gh issue close'
  assert_log_not_contains 'gh issue create'
}

@test "an unchanged main is neither red nor green" {
  FAKE_OPEN_ISSUE=7 report "$(needs false skipped skipped skipped)"
  [ ! -s "$COMMAND_LOG" ]
}

@test "a scheduled run skips only a green commit without an open issue, a run by hand never does" {
  job changes | sed '1,/^        run: |$/d; s/^          //' > "$BATS_TEST_TMPDIR/changes.sh"
  grep -q 'set -euo pipefail' "$BATS_TEST_TMPDIR/changes.sh"
  local event green red expected
  while read -r event green red expected; do
    : > "$BATS_TEST_TMPDIR/output"
    GITHUB_EVENT_NAME="$event" FAKE_GREEN_RUNS="$green" FAKE_RED="$red" GH_REPO=a/b GITHUB_SHA=abc COMMAND_LOG="$COMMAND_LOG" PATH="$STUB_BIN_DIR:$PATH" \
      GITHUB_OUTPUT="$BATS_TEST_TMPDIR/output" run bash "$BATS_TEST_TMPDIR/changes.sh"
    [ "$status" -eq 0 ]
    [ "$(cat "$BATS_TEST_TMPDIR/output")" = "run=$expected" ]
  done <<< $'schedule 0 0 true\nschedule 1 0 false\nschedule 1 1 true\nworkflow_dispatch 1 0 true'
  assert_log_contains 'status=success&head_sha=abc'
  assert_log_contains 'gh issue list --label nightly-failure --state open'
}

@test "the nightly run covers the moved suites and reports every job" {
  local name
  grep -qxF "    - cron: '0 0 * * *'" "$NIGHTLY"
  grep -qxF '  workflow_dispatch:' "$NIGHTLY"
  job shard | grep -qxF '        run: make test-mutation-shard'
  job merge | grep -qxF '        run: make merge-mutation-reports'
  job memory-leak-testing | grep -qxF '        run: make test-memory-leak'
  job report | grep -qxF '    needs: [changes, shard, merge, memory-leak-testing]'
  job changes | grep -qxF '      run: ${{ steps.check.outputs.run }}'
  job merge | grep -qxF "    if: \${{ !cancelled() && needs.changes.outputs.run == 'true' }}"
  job report | grep -qxF "    if: \${{ always() && github.ref == 'refs/heads/main' }}"
  job report | grep -qxF '      issues: write'
  job report | grep -qxF '          NEEDS: ${{ toJSON(needs) }}'
  job report | grep -qxF '        run: bash scripts/ci/report-nightly.sh'
  for name in shard memory-leak-testing; do
    job "$name" | grep -qxF "    if: needs.changes.outputs.run == 'true'"
  done
}

@test "only the browser suites wait until a pull request is ready" {
  local drafts
  drafts="$(cd "$WORKFLOWS" && grep -lF 'github.event.pull_request.draft' *.yml | tr '\n' ' ')"
  [ "$drafts" = 'accessibility-testing.yml e2e-testing.yml performance-testing.yml visual-testing.yml ' ]
  local file
  for file in $drafts; do
    grep -qxF '    types: [opened, synchronize, reopened, ready_for_review]' "$WORKFLOWS/$file"
    # Every job of these workflows, and with the condition the right way round.
    [ "$(grep -cE '^  [a-z-]+:$' <<< "$(sed '1,/^jobs:$/d' "$WORKFLOWS/$file")")" -eq \
      "$(grep -cxF '    if: ${{ !github.event.pull_request.draft }}' "$WORKFLOWS/$file")" ]
  done
}

@test "a check that was joined into another job still runs, even after a failure, and can fail it" {
  local file target
  while read -r file target; do
    grep -xF -B 1 "        run: make $target" "$WORKFLOWS/$file.yml" | grep -qxF '        if: ${{ !cancelled() }}'
  done <<< $'static-testing lint-deps\nstatic-testing test-bats BATS_FORMATTER=tap\nstatic-testing test-release-signing
unit-testing test-integration\naccessibility-testing test-storybook'
  run grep -nE 'continue-on-error|\|\| true' "$NIGHTLY" "$WORKFLOWS"/{static,unit,accessibility}-testing.yml
  [ "$status" -eq 1 ]
  # The two jobs themselves have no condition.
  run grep -E '^    if:' "$WORKFLOWS/static-testing.yml" "$WORKFLOWS/unit-testing.yml"
  [ "$status" -eq 1 ]
}
