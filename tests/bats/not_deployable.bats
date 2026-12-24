#!/usr/bin/env bats

# ui-toolkit is a library: the platform must never discover or deploy it (S20.4).

load './test_helper.bash'

setup() { new_tree start; }

# Every case gets a fresh copy, so one finding cannot hide another.
new_tree() {
  export TREE="$BATS_TEST_TMPDIR/$1"
  mkdir -p "$TREE/src"
  cp -r "$PROJECT_ROOT/.github" "$PROJECT_ROOT/scripts" "$PROJECT_ROOT/Makefile" "$PROJECT_ROOT/docker-compose.yml" "$TREE/"
}

check() { run bash "$PROJECT_ROOT/scripts/ci/check-not-deployable.sh" "$TREE"; }

rejects() {
  check
  [ "$status" -eq 1 ]
  assert_output_contains "$1"
}

add_workflow() { printf '%s\n' "$1" > "$TREE/.github/workflows/extra.yml"; }

@test "make lint-not-deployable passes on this repository and is part of make lint" {
  run make -s -C "$PROJECT_ROOT" lint-not-deployable
  [ "$status" -eq 0 ]
  grep -qE '^lint:.* lint-not-deployable( |$)' "$PROJECT_ROOT/Makefile"
  grep -qF 'run: make lint-not-deployable' "$PROJECT_ROOT/.github/workflows/static-testing.yml"
}

@test "an unchanged copy passes" {
  check
  [ "$status" -eq 0 ]
}

@test "a deploy directory fails, also when it is empty" {
  mkdir "$TREE/deploy"
  rejects 'deploy/ exists'
}

@test "a chart file fails wherever it is" {
  local file count=0
  for file in deploy/chart/Chart.yaml deploy/chart/release.yaml deploy/chart/values-test.yaml charts/x/Chart.yaml; do
    count=$((count + 1))
    new_tree "chart-$count"
    mkdir -p "$TREE/$(dirname "$file")"
    : > "$TREE/$file"
    rejects "$file"
  done
}

@test "a call of a platform service workflow fails" {
  local name
  for name in service-publish service-ci; do
    add_workflow "    uses: VilnaCRM-Org/bootstrap-infrastructure/.github/workflows/$name.yml@main"
    rejects 'platform service workflow'
    add_workflow "    'uses': >-
      VilnaCRM-Org/bootstrap-infrastructure/.github/workflows/$name.yml@main"
    rejects 'platform service workflow'
  done
}

@test "a workflow that may push a package fails" {
  local grant
  for grant in 'packages: write' "packages: 'write'" 'permissions: write-all' '{ contents: read, packages: write }'; do
    add_workflow "      $grant"
    rejects 'may push a package'
  done
}

@test "a registry name of ui-toolkit fails" {
  local image
  for image in ghcr.io/vilnacrm-org/ui-toolkit ghcr.io/VilnaCRM-Org/charts/ui-toolkit \
    'ghcr.io/${{ github.repository_owner }}/ui-toolkit' 'ghcr.io/${{ github.repository }}'; do
    add_workflow "        run: docker push $image:1"
    rejects 'image or chart'
  done
}

@test "an image push fails in a workflow and in a script, whatever the image is called" {
  local push
  for push in 'docker push "$IMAGE"' 'docker buildx build --push .' 'helm push chart.tgz "$REGISTRY"' \
    '$(DOCKER) push $(IMAGE)' '$(DOCKER_COMPOSE) push' 'docker compose push' 'docker-compose push "$IMAGE"'; do
    printf '%s\n' "$push" > "$TREE/scripts/push.sh"
    rejects 'scripts/push.sh:1 pushes an image or chart'
  done
  : > "$TREE/scripts/push.sh"
  add_workflow '          push: true'
  rejects 'extra.yml:1 pushes an image or chart'
}

@test "a second Storybook upload beside GitHub Pages fails" {
  add_workflow '        run: aws s3 sync storybook-static s3://bucket'
  rejects 'Storybook is only on GitHub Pages'
}

@test "a symbolic link does not hide a chart" {
  ln -s /nowhere "$TREE/src/Chart.yaml"
  rejects 'src/Chart.yaml is a chart file'
  ln -s /nowhere "$TREE/deploy"
  rejects 'deploy/ exists'
}

@test "a quoted Pages action still counts as GitHub Pages" {
  local workflow="$TREE/.github/workflows/storybook-deploy.yml"
  sed -E "s#uses: (actions/deploy-pages@[^ ]+)#'uses': '\1'#" "$workflow" > "$BATS_TEST_TMPDIR/changed.yml"
  grep -qF "'uses': 'actions/deploy-pages@" "$BATS_TEST_TMPDIR/changed.yml"
  cp "$BATS_TEST_TMPDIR/changed.yml" "$workflow"
  check
  [ "$status" -eq 0 ]
}

@test "a Storybook deploy that leaves GitHub Pages fails" {
  local workflow="$TREE/.github/workflows/storybook-deploy.yml"
  sed 's#uses: actions/deploy-pages@#uses: other/deploy@#' "$workflow" > "$BATS_TEST_TMPDIR/changed.yml"
  cp "$BATS_TEST_TMPDIR/changed.yml" "$workflow"
  rejects 'actions/deploy-pages'
  mv "$workflow" "$BATS_TEST_TMPDIR/aside.yml"
  rejects 'actions/deploy-pages'
}

@test "the word deploy in a source file, a comment or node_modules is no finding" {
  mkdir -p "$TREE/node_modules/x"
  : > "$TREE/node_modules/x/Chart.yaml"
  : > "$TREE/src/deploy"
  add_workflow '# uses: VilnaCRM-Org/bootstrap-infrastructure/.github/workflows/service-publish.yml'
  check
  [ "$status" -eq 0 ]
}

@test "every finding is reported in one run, and a tree without workflows fails" {
  mkdir -p "$TREE/deploy/chart"
  : > "$TREE/deploy/chart/Chart.yaml"
  add_workflow '      packages: write'
  rejects 'deploy/ exists'
  assert_output_contains 'Chart.yaml'
  assert_output_contains 'may push a package'
  mv "$TREE/.github" "$BATS_TEST_TMPDIR/aside"
  check
  [ "$status" -eq 1 ]
}
