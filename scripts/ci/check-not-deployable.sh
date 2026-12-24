#!/usr/bin/env bash
# Fails when this library starts to look like a service of the platform (S20.4).
#
#   check-not-deployable.sh [root]
#
# The ApplicationSet of bootstrap-infrastructure deploys a repository that is in the tenant catalog
# and holds deploy/chart/release.yaml, with a chart and an image that service-publish.yml pushed.
# This repository must have none of these. Storybook stays on GitHub Pages.
set -euo pipefail

root="${1:-.}"
workflows="$root/.github/workflows"
storybook="$workflows/storybook-deploy.yml"
findings=0
# An image name can be built from variables, so the push itself is looked for as well.
published_by=()
for path in .github Makefile docker-compose.yml scripts; do
  [ ! -e "$root/$path" ] || published_by+=("$root/$path")
done

finding() {
  printf '::error::%s\n' "$1" >&2
  findings=$((findings + 1))
}

[ -d "$workflows" ] || {
  echo "::error::$workflows is missing, refusing to report a vacuous pass" >&2
  exit 1
}

if [ -e "$root/deploy" ] || [ -L "$root/deploy" ]; then
  finding "deploy/ exists: the platform discovers a service by deploy/chart/release.yaml"
fi

while IFS= read -r file; do
  finding "${file#"$root"/} is a chart file, and ui-toolkit is never deployed"
done < <(find "$root" \( -name node_modules -o -name .git \) -prune -o \( -type f -o -type l \) \
  \( -name Chart.yaml -o -name Chart.yml -o -name release.yaml -o -name 'values-*.yaml' \) -print | sort)

# Prints "<file>:<line>" of every match outside a YAML or shell comment. This script names what it
# looks for, so it is left out.
matches() {
  local pattern="$1" found status=0
  shift
  found="$(grep -rnHiE "$pattern" "$@")" || status=$?
  if [ "$status" -gt 1 ]; then
    echo "::error::the search for '$pattern' failed" >&2
    return "$status"
  fi
  awk -F: '$1 !~ /\/check-not-deployable\.sh$/ && $0 !~ /^[^:]+:[0-9]+:[[:space:]]*#/ && NF { print $1 ":" $2 }' <<< "$found"
}

report() {
  local message="$1" lines line
  shift
  lines="$(matches "$@")"
  while IFS= read -r line; do
    [ -z "$line" ] || finding "${line#"$root"/} $message"
  done <<< "$lines"
}

report 'calls a platform service workflow' '/service-(publish|ci)\.ya?ml' "$workflows"
report 'may push a package, and ui-toolkit publishes no image or chart' \
  'packages["'\'']?:[[:space:]]*["'\'']?write|permissions:[[:space:]]*["'\'']?write-all' "$workflows"
report 'names a ui-toolkit image or chart in the registry' \
  'ghcr\.io/(vilnacrm-org|\$\{\{[^}]*\}\})/(charts/)?ui-toolkit|ghcr\.io/\$\{\{[[:space:]]*github\.repository' \
  "${published_by[@]}"
report 'pushes an image or chart' \
  'docker([-_]compose)?[)}]? (compose |image )?push|helm push|--push([^-]|$)|push:[[:space:]]*["'\'']?true|docker/login-action' "${published_by[@]}"
report 'uploads to a host, and Storybook is only on GitHub Pages' \
  '(^|[^[:alnum:]])(aws s3|gsutil|gcloud storage|netlify|vercel|wrangler|rclone|rsync)([^[:alnum:]]|$)' "${published_by[@]}"

pages=''
[ ! -f "$storybook" ] || pages="$(matches 'uses["'\'']?:[[:space:]]*["'\'']?actions/deploy-pages@' "$storybook")"
[ -n "$pages" ] || finding ".github/workflows/storybook-deploy.yml does not publish through actions/deploy-pages"

if [ "$findings" -ne 0 ]; then
  echo "ui-toolkit is a library: see 'Never a deployable service' in CONTRIBUTING.md" >&2
  exit 1
fi
echo "ui-toolkit has no chart, no platform workflow and no registry package; Storybook is on GitHub Pages"
