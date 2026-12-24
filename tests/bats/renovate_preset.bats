#!/usr/bin/env bats

# The shared bump rule that crm and website extend (S20.3).

load './test_helper.bash'

PRESET="$PROJECT_ROOT/.github/renovate/ui-toolkit-consumer.json"

rejects() {
  jq "$1" "$PRESET" > "$BATS_TEST_TMPDIR/preset.json"
  run bash "$PROJECT_ROOT/scripts/ci/check-renovate-preset.sh" "$BATS_TEST_TMPDIR/preset.json"
  [ "$status" -eq 1 ]
}

@test "make lint-renovate-preset passes on the preset and is part of make lint" {
  run make -s -C "$PROJECT_ROOT" lint-renovate-preset RUN_BUN=
  [ "$status" -eq 0 ]
  grep -qE '^lint:.* lint-renovate-preset( |$)' "$PROJECT_ROOT/Makefile"
  # jq is in the image, not a documented requirement of the host.
  make -n -C "$PROJECT_ROOT" lint-renovate-preset | grep -qF 'docker compose run --rm bun bash scripts/ci/check-renovate-preset.sh'
  grep -qF 'run: make lint-renovate-preset' "$PROJECT_ROOT/.github/workflows/static-testing.yml"
}

@test "automerge fails wherever it is switched on" {
  rejects '.automerge = true'
  rejects '.platformAutomerge = true'
  rejects 'del(.automerge)'
  rejects '.packageRules[0].automerge = true'
  rejects '.packageRules += [{"minor":{"automerge":true}}]'
}

@test "prereleases and unsigned versions stay excluded" {
  rejects '.ignoreUnstable = false'
  rejects '.packageRules[0].ignoreUnstable = false'
  rejects 'del(.packageRules[0].allowedVersions)'
  rejects '.packageRules[0].allowedVersions = ">=0.5.0"'
  rejects '.packageRules += [{"allowedVersions":"*"}]'
}

@test "the preset may touch only the ui-toolkit release" {
  rejects '.enabledManagers += ["npm"]'
  rejects 'del(.enabledManagers)'
  rejects '.customManagers += [.customManagers[0]]'
  rejects '.customManagers[0].packageNameTemplate = "evil/ui-toolkit"'
  rejects '.packageRules[0].matchPackageNames = ["x"]'
  rejects '.packageRules += [{"matchPackageNames":["x"]}]'
  rejects 'del(.customManagers[0].extractVersionTemplate)'
}

@test "the preset inherits nothing and runs no command" {
  rejects '.extends = [":automergeAll"]'
  rejects '.packageRules[0].extends = ["github>evil/preset"]'
  rejects '.postUpgradeTasks = {"commands":["evil"]}'
}

@test "the preset holds no credential, and a broken file fails" {
  rejects '.hostRules = [{"matchHost":"x"}]'
  rejects '.packageRules[0].npmToken = "x"'
  rejects '(.automerge = true), .'
  assert_output_contains 'is not one JSON object'
  printf 'not json' > "$BATS_TEST_TMPDIR/broken.json"
  run bash "$PROJECT_ROOT/scripts/ci/check-renovate-preset.sh" "$BATS_TEST_TMPDIR/broken.json"
  [ "$status" -ne 0 ]
}

@test "make validate-renovate-preset runs the digest-pinned Renovate and its own workflow calls it" {
  grep -qE '^RENOVATE_IMAGE *[:?]?= *renovate/renovate:[0-9.]+@sha256:[0-9a-f]{64}$' "$PROJECT_ROOT/Makefile"
  run make -s -n -C "$PROJECT_ROOT" validate-renovate-preset
  assert_output_contains 'renovate-config-validator --strict'
  grep -qF 'run: make validate-renovate-preset' "$PROJECT_ROOT/.github/workflows/renovate-preset.yml"
}
