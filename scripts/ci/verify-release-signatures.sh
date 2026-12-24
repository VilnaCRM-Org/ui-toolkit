#!/usr/bin/env bash
# Verifies the only tarball in a directory against the signature bundles beside it.
#
#   verify-release-signatures.sh <dist> [public-key]
#
# Checks the key signature, the keyless signature and the build provenance, and exits non-zero when
# one is missing or wrong. The public key is the committed one, never the copy in the release.
# Needs bash, cosign, jq and sha256sum. COSIGN_TRUSTED_ROOT names a Sigstore trusted_root.json for a
# machine that cannot reach the Sigstore TUF repository.
#
# Consumers call .github/actions/verify-release, or copy this file and release-signing-policy.sh
# into their repository: copy, review, commit; never fetch it at install time.
#
# VERIFY_DRY_RUN=1 checks the key signature only. It is refused in the release workflow.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/ci/release-signing-policy.sh
. "$here/release-signing-policy.sh"

dist="${1:?usage: verify-release-signatures.sh <dist> [public-key]}"
public_key="${2:-$here/../../config/cosign.pub}"

if [ "${VERIFY_DRY_RUN:-0}" = "1" ]; then
  refuse_dry_run_in_release VERIFY_DRY_RUN
fi

[ -s "$public_key" ] || signing_error "the public key $public_key is missing"
tarball="$(release_tarball "$dist")"
name="$(basename "$tarball")"
log="$(mktemp)"
trap 'rm -f "$log"' EXIT

trusted_root=()
if [ -n "${COSIGN_TRUSTED_ROOT:-}" ]; then
  trusted_root=(--trusted-root "$COSIGN_TRUSTED_ROOT")
fi

# The repository, branch and event are claims of the run that asked for the certificate.
signer=(
  --certificate-identity "$RELEASE_SIGNER_IDENTITY"
  --certificate-oidc-issuer "$RELEASE_SIGNER_ISSUER"
  --certificate-github-workflow-repository "$RELEASE_REPOSITORY"
  --certificate-github-workflow-ref "$RELEASE_SOURCE_REF"
  --certificate-github-workflow-trigger push
)

require_bundle() {
  [ -s "$tarball$1" ] || signing_error "$name is not signed: the bundle $name$1 is missing"
}

# The digest a signature bundle was made for, as hex.
signed_digest() {
  jq -r '.messageSignature.messageDigest.digest // ""' "$1" | base64 -d | od -An -v -tx1 | tr -d ' \n'
}

reject() {
  local what="$1" bundle="$2"
  tail -n 1 "$log" >&2
  if grep -qE 'certificate identity|CertificateIdentity' "$log"; then
    signing_error "$what of $name: identity mismatch, it was not made by $RELEASE_SIGNER_IDENTITY"
  fi
  if grep -qE 'TUF|dial tcp|timeout|connection' "$log"; then
    signing_error "$what of $name: could not be checked, Sigstore is not reachable"
  fi
  if grep -q 'digests do not match' "$log" \
    || { jq -e '.messageSignature' "$bundle" > /dev/null 2>&1 \
      && [ "$(signed_digest "$bundle")" != "$(sha256sum < "$tarball" | cut -d' ' -f1)" ]; }; then
    signing_error "$what of $name: the tarball is not the one that was signed"
  fi
  signing_error "$what of $name is invalid: $3"
}

require_bundle "$KEY_BUNDLE_SUFFIX"
if [ "${VERIFY_DRY_RUN:-0}" != "1" ]; then
  require_bundle "$KEYLESS_BUNDLE_SUFFIX"
  require_bundle "$PROVENANCE_BUNDLE_SUFFIX"
fi

# The key signature is not in the transparency log on purpose, see sign-release-tarball.sh.
bundle="$tarball$KEY_BUNDLE_SUFFIX"
cosign verify-blob --key "$public_key" --insecure-ignore-tlog=true --bundle "$bundle" "$tarball" \
  > /dev/null 2> "$log" || reject 'the key signature' "$bundle" "key mismatch with $public_key"
echo "$name: key signature verified"

# The signature covers the bytes, not the file name. Without this an old signed tarball would pass
# under the name of a new version.
packed="$(tar -xzOf "$tarball" package/package.json | jq -r '"\(.name) \(.version)"')" \
  || signing_error "$name: the package.json of the signed tarball is not readable"
if [ "$packed" != "@vilnacrm/ui-toolkit $(sed -E 's/^vilnacrm-ui-toolkit-(.*)\.tgz$/\1/' <<< "$name")" ]; then
  signing_error "$name: version mismatch, the signed tarball holds $packed"
fi

if [ "${VERIFY_DRY_RUN:-0}" = "1" ]; then
  echo "$name: keyless signature and provenance SKIPPED (dry run)"
  exit 0
fi

bundle="$tarball$KEYLESS_BUNDLE_SUFFIX"
# cosign also accepts the provenance here, and one proof must not count twice.
jq -e '.messageSignature' "$bundle" > /dev/null 2>&1 \
  || signing_error "the keyless signature of $name is invalid: the bundle holds no signature of the tarball"
cosign verify-blob "${signer[@]}" ${trusted_root[@]+"${trusted_root[@]}"} --bundle "$bundle" "$tarball" \
  > /dev/null 2> "$log" || reject 'the keyless signature' "$bundle" 'signature mismatch'
echo "$name: keyless signature verified"

bundle="$tarball$PROVENANCE_BUNDLE_SUFFIX"
cosign verify-blob-attestation "${signer[@]}" ${trusted_root[@]+"${trusted_root[@]}"} \
  --type slsaprovenance1 --bundle "$bundle" "$tarball" \
  > /dev/null 2> "$log" || reject 'the provenance' "$bundle" 'attestation mismatch'
echo "$name: provenance verified"
