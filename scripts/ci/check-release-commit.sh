#!/usr/bin/env bash
# Fails when a release commit from another job is more than a version bump, before it is pushed.
#
#   check-release-commit.sh <tag> <source-commit>
#
# The signatures and the provenance name <source-commit>. So the tagged commit must have it as its
# only parent and may change only CHANGELOG.md and the version in package.json.
set -euo pipefail

tag="${1:?usage: check-release-commit.sh <tag> <source-commit>}"
source_commit="${2:?usage: check-release-commit.sh <tag> <source-commit>}"

refuse() {
  printf '::error::release commit of %s: %s\n' "$tag" "$1" >&2
  exit 1
}

[[ "$tag" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || refuse 'the tag is not vX.Y.Z'

parents="$(git show --no-patch --format=%P "refs/tags/$tag^{commit}")"
[ "$parents" = "$source_commit" ] || refuse "its parent is '$parents', not $source_commit"

changes="$(git diff --no-renames --name-status "$source_commit" "refs/tags/$tag^{commit}")"
while IFS=$'\t' read -r status path; do
  case "$status $path" in
    'M package.json' | 'M CHANGELOG.md') ;;
    *) refuse "it changes $path ($status)" ;;
  esac
done <<< "$changes"

before="$(git show "$source_commit:package.json" | jq -S 'del(.version)')"
after="$(git show "refs/tags/$tag:package.json" | jq -S 'del(.version)')"
[ "$before" = "$after" ] || refuse 'it changes more of package.json than the version'

version="$(git show "refs/tags/$tag:package.json" | jq -r .version)"
[ "v$version" = "$tag" ] || refuse "package.json has version $version"

echo "release commit of $tag is $source_commit plus the version bump"
