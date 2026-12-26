#!/usr/bin/env bash
# Who may sign a release and how the signature assets are named. Sourced by the signer, the
# verifiers and the tests, so the strings exist once. A consumer that vendors
# verify-release-signatures.sh copies this file next to it.
# shellcheck disable=SC2034

RELEASE_REPOSITORY='VilnaCRM-Org/ui-toolkit'
RELEASE_WORKFLOW_PATH='.github/workflows/autorelease.yml'
RELEASE_SOURCE_REF='refs/heads/main'
RELEASE_SIGNER_IDENTITY="https://github.com/$RELEASE_REPOSITORY/$RELEASE_WORKFLOW_PATH@$RELEASE_SOURCE_REF"
RELEASE_SIGNER_ISSUER='https://token.actions.githubusercontent.com'

# The same pin as tools.cosign in platform/versions.yaml of bootstrap-infrastructure.
COSIGN_VERSION='3.1.6'
COSIGN_LINUX_AMD64_SHA256='318a99ade4156a0c4113aa983b46c0a0830fa7896a096c63121ee47b610a94c6'

KEYLESS_BUNDLE_SUFFIX='.keyless.sigstore.json'
KEY_BUNDLE_SUFFIX='.key.sigstore.json'
PROVENANCE_BUNDLE_SUFFIX='.provenance.sigstore.json'
PUBLIC_KEY_ASSET='cosign.pub'

# The first bun that always compares a tarball with its hash in bun.lock. bun 1.3 never does, and 1.4.0
# to 1.4.3 trust the bytes in their cache.
CONSUMER_MIN_BUN='1.4.4'

signing_error() {
  printf '::error::%s\n' "$1" >&2
  exit 1
}

# Prints the only tarball in a directory.
release_tarball() {
  local dist="$1" candidate
  local -a tarballs=()
  for candidate in "$dist"/*.tgz; do
    [ -f "$candidate" ] && tarballs+=("$candidate")
  done
  if [ "${#tarballs[@]}" -ne 1 ]; then
    signing_error "expected exactly one tarball in $dist/, found ${#tarballs[@]}"
  fi
  printf '%s\n' "${tarballs[0]}"
}

# The dry-run switches skip the keyless signature and the provenance, so the release workflow
# must never reach them. GITHUB_WORKFLOW_REF names the workflow file and cannot be set by it.
refuse_dry_run_in_release() {
  case "${GITHUB_WORKFLOW_REF:-}" in
    */"$RELEASE_WORKFLOW_PATH"@*) signing_error "$1 is not allowed in $RELEASE_WORKFLOW_PATH" ;;
  esac
}
