#!/usr/bin/env bats

# Coverage for scripts/ci/check-release-commit.sh. git is a stub because the Alpine image that runs
# this suite has none, see check_release_version.bats.

load './test_helper.bash'

setup() {
  setup_stub_dir
  export FAKE_PARENTS=source-sha FAKE_CHANGES="$BATS_TEST_TMPDIR/changes"
  export FAKE_BEFORE='{"name":"kit","version":"1.0.0"}' FAKE_AFTER='{"version":"1.1.0","name":"kit"}'
  printf 'M\tCHANGELOG.md\nM\tpackage.json\n' > "$FAKE_CHANGES"
  cat > "$STUB_BIN_DIR/git" <<'STUB'
#!/usr/bin/env bash
printf 'git %s\n' "$*" >> "${COMMAND_LOG:?}"
case "$*" in
  'show --no-patch --format=%P refs/tags/v1.1.0^{commit}') printf '%s\n' "$FAKE_PARENTS" ;;
  'diff --no-renames --name-status source-sha refs/tags/v1.1.0^{commit}') cat "$FAKE_CHANGES" ;;
  'show source-sha:package.json') printf '%s\n' "$FAKE_BEFORE" ;;
  'show refs/tags/v1.1.0:package.json') printf '%s\n' "$FAKE_AFTER" ;;
  *) echo "unexpected git invocation: $*" >&2; exit 1 ;;
esac
STUB
  chmod +x "$STUB_BIN_DIR/git"
}

check() { run bash "$PROJECT_ROOT/scripts/ci/check-release-commit.sh" "${1:-v1.1.0}" source-sha; }

rejects() {
  check
  [ "$status" -eq 1 ]
  assert_output_contains "$1"
}

@test "a version bump on top of the source commit passes" {
  check
  [ "$status" -eq 0 ]
  assert_output_contains 'is source-sha plus the version bump'
}

@test "another parent, a merge commit or a root commit fails" {
  local parents
  for parents in other-sha 'source-sha other-sha' ''; do
    FAKE_PARENTS="$parents" rejects "its parent is '$parents'"
  done
}

@test "a changed, added or deleted other file fails" {
  local change
  for change in 'M\tMakefile' 'A\t.github/workflows/x.yml' 'D\tpackage.json' 'T\tCHANGELOG.md'; do
    printf 'M\tpackage.json\n%b\n' "$change" > "$FAKE_CHANGES"
    rejects "it changes $(printf '%b' "$change" | cut -f2)"
  done
}

@test "any package.json change besides the version fails" {
  FAKE_AFTER='{"name":"kit","version":"1.1.0","scripts":{"postinstall":"x"}}' rejects 'more of package.json than the version'
}

@test "a version that is not the tag, or a tag that is not a stable version, fails" {
  FAKE_AFTER='{"name":"kit","version":"1.2.0"}' rejects 'package.json has version 1.2.0'
  local tag
  for tag in 1.1.0 v1.1 v1.1.0-rc.1 'v1.1.0 x' '--help'; do
    check "$tag"
    [ "$status" -eq 1 ]
    assert_output_contains 'the tag is not vX.Y.Z'
  done
}
