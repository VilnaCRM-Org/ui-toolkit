#!/usr/bin/env bash
# Fails when the shared Renovate preset could merge a bump by itself, offer an unsigned or
# prerelease version, or touch another dependency. `make validate-renovate-preset` checks its syntax.
#
#   check-renovate-preset.sh [preset]
set -euo pipefail

preset="${1:-.github/renovate/ui-toolkit-consumer.json}"
failed=0

require() {
  if ! jq -e "$2" "$preset" > /dev/null; then
    printf '::error::%s: %s\n' "$preset" "$1" >&2
    failed=1
  fi
}

jq -e -s 'length == 1 and (.[0] | type == "object")' "$preset" > /dev/null || {
  echo "::error::$preset is not one JSON object" >&2
  exit 1
}

require 'automerge and platformAutomerge must be false everywhere' \
  '.automerge == false and .platformAutomerge == false
   and ([.. | objects | (.automerge?, .platformAutomerge?) | select(. != null and . != false)] | length == 0)'
require 'ignoreUnstable must stay true, prereleases are not offered' \
  '.ignoreUnstable == true and ([.. | objects | .ignoreUnstable? | select(. == false)] | length == 0)'
require 'only the custom.regex manager may be enabled, the consumers use Dependabot for the rest' \
  '.enabledManagers == ["custom.regex"] and (.customManagers | length == 1)'
require 'the manager must read the stable releases of VilnaCRM-Org/ui-toolkit' \
  '.customManagers[0] | .datasourceTemplate == "github-releases" and .packageNameTemplate == "VilnaCRM-Org/ui-toolkit"
   and .extractVersionTemplate == "^v(?<version>[0-9]+\\.[0-9]+\\.[0-9]+)$"'
require 'the only package rule must match VilnaCRM-Org/ui-toolkit' \
  '[.packageRules[].matchPackageNames] == [["VilnaCRM-Org/ui-toolkit"]]'
require 'a preset must inherit nothing and run no command' \
  '[.. | objects | keys[] | select(. == "extends" or . == "postUpgradeTasks")] | length == 0'
require 'v0.8.0 and older are not signed, so allowedVersions must be ">0.8.0"' \
  '[.. | objects | .allowedVersions? | select(. != null)] == [">0.8.0"]'
require 'a preset must hold no credential and no host rule' \
  '[.. | objects | keys[] | select(test("token|password|secret|encrypted|hostRules"; "i"))] | length == 0'

[ "$failed" -eq 0 ] || exit 1
echo "$preset opens reviewed bumps of signed stable releases only"
