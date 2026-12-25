#!/usr/bin/env bats

# Contract for the release push (issue #160).
#
# The changelog action's own push is `git push origin <branch> --follow-tags`,
# which sends the tag ref and the branch ref in one command but not in one
# transaction. Branch protection rejected the branch ref (GH006) while the tag
# landed anyway, stranding v0.2.0 and v0.4.0 and wedging every later release
# behind the version preflight. These tests pin the shape that cannot strand a
# tag: the action does not push at all, and the workflow sends the branch ref
# before the tag ref. A second contract (issue #162) pins what happens when main
# declines the branch ref: the step names the App and the issue that carries the
# admin steps, and it still fails before the tag ref is ever sent.
#
# Every assertion below reads EXECUTABLE lines only, so a comment that quotes the
# banned command -- documenting the failure it exists to prevent -- can never
# satisfy or fail the shape being asked for. `workflow_code` strips comment lines
# while keeping the original line numbers, so the ordering assertions still
# compare real positions.

load './test_helper.bash'

WORKFLOW() {
  printf '%s' "$PROJECT_ROOT/.github/workflows/autorelease.yml"
}

workflow_code() {
  grep -n '' "$(WORKFLOW)" | grep -vE '^[0-9]+:[[:space:]]*#'
}

# First matching executable line number, or empty when the pattern is only prose.
code_line() {
  workflow_code | grep -E "$1" | head -n 1 | cut -d: -f1
}

# The executable lines of ONE step: its `- name:` line through the line before
# the next step's. Three later steps carry the same skip condition as the push
# step, so an assertion read over the whole workflow still passes when the push
# step alone loses its `if` -- the condition has to be read inside this block.
step_code() {
  workflow_code | awk -v name="$1" '
    $0 ~ ("^[0-9]+: +- name: " name "$") { inside = 1; print; next }
    inside && /^[0-9]+: +- name: / { exit }
    inside { print }
  '
}

@test "the autorelease workflow exists" {
  run test -f "$(WORKFLOW)"
  [ "$status" -eq 0 ]
}

@test "the changelog action is told not to push" {
  [ -n "$(code_line '^[0-9]+: +git-push: false$')" ]
}

@test "no executable step pushes a branch and its tags in one --follow-tags command" {
  [ -z "$(code_line -- '--follow-tags')" ]
}

@test "the comment filter reads code, not prose (fail-open guard)" {
  # Without the filter every assertion here is vacuous, because the workflow's
  # own comment quotes `--follow-tags`. Prove both directions on fixtures.
  local commented="$BATS_TEST_TMPDIR/commented.yml"
  local executed="$BATS_TEST_TMPDIR/executed.yml"

  printf '  # git push origin main --follow-tags\n' > "$commented"
  printf '  run: git push origin main --follow-tags\n' > "$executed"

  run bash -c "grep -n '' '$commented' | grep -vE '^[0-9]+:[[:space:]]*#' | grep -- --follow-tags"
  [ "$status" -ne 0 ]

  run bash -c "grep -n '' '$executed' | grep -vE '^[0-9]+:[[:space:]]*#' | grep -- --follow-tags"
  [ "$status" -eq 0 ]
}

@test "the branch ref is pushed before the tag ref" {
  local branch_line tag_line

  branch_line="$(code_line 'git push .*HEAD:')"
  tag_line="$(code_line 'git push .*refs/tags/')"

  [ -n "$branch_line" ]
  [ -n "$tag_line" ]
  [ "$branch_line" -lt "$tag_line" ]
}

@test "the tag is pushed as a fully qualified ref, not a bare name" {
  [ -n "$(code_line 'git push .*"refs/tags/\$\{RELEASE_TAG\}"')" ]
}

# The executable lines of ONE job, comments removed.
job_code() {
  workflow_code | sed -E 's/^[0-9]+://' | awk -v name="$1:" '
    /^  [a-z-]+:$/ { inside = ($1 == name) }
    inside { print }
  '
}

@test "sign and publish are skipped when the changelog action produced no release" {
  local job
  job_code build | grep -qF 'skipped: ${{ steps.changelog.outputs.skipped }}'
  for job in sign publish; do
    job_code "$job" | grep -qxF "    if: \${{ needs.build.outputs.skipped == 'false' }}"
  done
}

@test "publish waits for the build and the signatures, and only publish pushes or releases" {
  local job
  job_code sign | grep -qxF '    needs: build'
  job_code publish | grep -qxF '    needs: [build, sign]'
  for job in build sign; do
    run grep -E 'git push|gh release|VILNACRM_APP' <<< "$(job_code "$job")"
    [ "$status" -eq 1 ]
  done
}

@test "only sign has an OIDC token and the signing secrets, in the main-only publish environment" {
  local job
  job_code sign | grep -qxF '      id-token: write'
  job_code sign | grep -qxF '    environment: publish'
  [ "$(job_code sign | grep -c 'secrets\.COSIGN_')" -eq 2 ]
  for job in build publish; do
    run grep -E 'id-token|attestations|COSIGN_(PRIVATE_KEY|PASSWORD)' <<< "$(job_code "$job")"
    [ "$status" -eq 1 ]
  done
}

@test "the build job runs the package code, so it has no secret, environment or write permission" {
  run grep -E 'secrets\.|environment:|: write' <<< "$(job_code build)"
  [ "$status" -eq 1 ]
}

@test "no step of the release may fail unnoticed, and no job has more rights than it names" {
  local job
  run grep -E 'continue-on-error|\|\| (true|:)|write-all' <<< "$(workflow_code)"
  [ "$status" -eq 1 ]
  workflow_code | sed -E 's/^[0-9]+://' | grep -qxF 'permissions: {}'
  [ "$(workflow_code | sed -E 's/^[0-9]+://' | sed -n '/^on:$/,/paths-ignore/p')" = $'on:\n  push:\n    branches:\n      - main\n    paths-ignore:' ]
  [ "$(workflow_code | grep -c 'uses: actions/checkout@')" -eq "$(workflow_code | grep -c 'persist-credentials: false')" ]
  for job in sign publish; do
    job_code "$job" | grep -qxE ' +(run: )?PATH="\$RUNNER_TEMP/cosign:\$PATH" make verify-release RELEASE_DIR=release'
  done
  job_code publish | grep -qxF '          permission-contents: write'
}

@test "publish verifies the signatures and the release commit before the App token and the push" {
  local previous=0 line name
  for name in 'Verify the signatures before anything is pushed' \
    'Accept the release commit only as a version bump of the triggering commit' \
    'Generate a token for the release App' 'Push the release commit, then its tag' 'Create Release'; do
    line="$(code_line "^[0-9]+: +- name: $name\$")"
    [ -n "$line" ]
    [ "$previous" -lt "$line" ]
    previous="$line"
  done
  job_code publish | grep -qF 'make verify-release RELEASE_DIR=release'
  job_code publish | grep -qF 'check-release-commit.sh "$RELEASE_TAG" "$GITHUB_SHA"'
}

@test "a re-run finishes a release whose commit is already on main" {
  local step
  step="$(step_code 'Push the release commit, then its tag')"
  grep -qF 'if git merge-base --is-ancestor HEAD FETCH_HEAD; then' <<< "$step"
  grep -qF 'elif ! git push "$remote" "HEAD:${GITHUB_REF}"' <<< "$step"
}

@test "the release commit stays on the commit that the provenance names" {
  job_code build | grep -qxF '          skip-git-pull: true'
}

@test "a GH006 on the branch push names the release App and the issue with the admin steps" {
  local step
  step="$(step_code 'Push the release commit, then its tag')"

  printf '%s\n' "$step" | grep -qE "grep -q 'GH006'"
  printf '%s\n' "$step" | grep -qF "\${APP_SLUG}"
  printf '%s\n' "$step" | grep -qF 'issue #162'
}

@test "the App slug the diagnostic prints comes from the token step" {
  local step
  step="$(step_code 'Push the release commit, then its tag')"

  printf '%s\n' "$step" | grep -qF 'APP_SLUG: ${{ steps.generate_token.outputs.app-slug }}'
}

@test "the GH006 diagnostic does not swallow the failure (fail-open guard)" {
  # The annotation is a courtesy; the exit is the contract. The step must still
  # exit non-zero after printing it, and before the tag ref is pushed -- an
  # annotation followed by a fall-through would land the tag on a rejected commit.
  local step error_line exit_line tag_line
  step="$(step_code 'Push the release commit, then its tag')"

  # Read inside the step: the credential check and the release step carry their
  # own `exit 1`, so a workflow-wide lookup would return the wrong one.
  error_line="$(printf '%s\n' "$step" | grep -E '::error::.*declined the release commit' | cut -d: -f1)"
  exit_line="$(printf '%s\n' "$step" | grep -E '^[0-9]+: +exit 1$' | cut -d: -f1)"
  tag_line="$(printf '%s\n' "$step" | grep -E 'git push .*refs/tags/' | cut -d: -f1)"

  [ -n "$error_line" ]
  [ -n "$exit_line" ]
  [ -n "$tag_line" ]
  [ "$error_line" -lt "$exit_line" ]
  [ "$exit_line" -lt "$tag_line" ]
}

@test "step_code stops at the next step, so the scoping above is real (fail-open guard)" {
  local step
  step="$(step_code 'Push the release commit, then its tag')"

  # Its own body is in range ...
  printf '%s\n' "$step" | grep -qE 'git push .*refs/tags/'
  # ... and the next step's name and body are not, which is the whole point: the
  # following steps repeat this step's skip condition verbatim.
  run grep -E 'Start docker build environment|make start-bun' <<< "$step"
  [ "$status" -ne 0 ]
}

@test "the version preflight still runs before the changelog action" {
  local preflight_line changelog_line

  preflight_line="$(code_line 'check-release-version\.sh')"
  changelog_line="$(code_line 'conventional-changelog-action@')"

  [ -n "$preflight_line" ]
  [ -n "$changelog_line" ]
  [ "$preflight_line" -lt "$changelog_line" ]
}

# Belt-and-braces only, and honest about it. The gate that actually protects a
# release is the preflight STEP in autorelease.yml, which runs against a full
# checkout with fetch-depth: 0. This assertion re-runs it against the working
# tree so a bump that raises a tag without raising package.json is caught on a
# developer machine, before it reaches main.
#
# It cannot gate CI: Dockerfile copies explicit paths and never `.git`, so inside
# the bats image the script fails closed on `could not list git tags` -- the
# repository is not a git repository there at all. Skipping is reported rather
# than silently passing, and the sibling suite check_release_version.bats covers
# the script's logic on purpose-built fixture repositories in every environment.
@test "package.json is at or above every release tag, so the next bump cannot collide" {
  if ! git -C "$PROJECT_ROOT" rev-parse --git-dir > /dev/null 2>&1; then
    skip "no .git in the build context; the release-time preflight covers this"
  fi

  run bash "$PROJECT_ROOT/scripts/ci/check-release-version.sh" "$PROJECT_ROOT"
  [ "$status" -eq 0 ]
}

@test "release job reads the App key from the main-only org-deploy-app environment (#370)" {
  workflow_code | grep -qE '^[0-9]+:    environment: org-deploy-app$'
  workflow_code | grep -qF 'secrets of the org-deploy-app environment'
  ! workflow_code | grep -qF 'They are organisation secrets'
}
