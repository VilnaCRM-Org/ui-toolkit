#!/usr/bin/env bash
# Signs the only tarball in a directory twice: with the organisation cosign key and keylessly.
#
#   sign-release-tarball.sh <dist>
#
# The key signature stays out of the transparency log, so it verifies with the public key and no
# network. The keyless one is logged in Rekor. COSIGN_PRIVATE_KEY and COSIGN_PASSWORD come from the
# environment and are never written to disk or printed.
#
# SIGN_DRY_RUN=1 signs with the key only and compares it with SIGN_DRY_RUN_PUBLIC_KEY. It is for the
# rehearsal with a throwaway key and is refused in the release workflow.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/ci/release-signing-policy.sh
. "$here/release-signing-policy.sh"

dist="${1:?usage: sign-release-tarball.sh <dist>}"
public_key="$here/../../config/cosign.pub"

if [ "${SIGN_DRY_RUN:-0}" = "1" ]; then
  refuse_dry_run_in_release SIGN_DRY_RUN
  public_key="${SIGN_DRY_RUN_PUBLIC_KEY:?SIGN_DRY_RUN needs SIGN_DRY_RUN_PUBLIC_KEY}"
fi

[ -n "${COSIGN_PRIVATE_KEY:-}" ] || signing_error "COSIGN_PRIVATE_KEY is empty, refusing to publish without the key signature"
[ -n "${COSIGN_PASSWORD:-}" ] || signing_error "COSIGN_PASSWORD is empty, refusing to publish without the key signature"
[ -s "$public_key" ] || signing_error "the public key $public_key is missing"

tarball="$(release_tarball "$dist")"

if ! derived="$(cosign public-key --key env://COSIGN_PRIVATE_KEY 2> /dev/null)"; then
  signing_error "COSIGN_PRIVATE_KEY cannot be opened with COSIGN_PASSWORD"
fi
if [ "$(tr -d '[:space:]' <<< "$derived")" != "$(tr -d '[:space:]' < "$public_key")" ]; then
  signing_error "COSIGN_PRIVATE_KEY does not match the public key $public_key"
fi

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
# A signing configuration without a transparency log or timestamp service.
printf '{"mediaType":"application/vnd.dev.sigstore.signingconfig.v0.2+json"}\n' > "$work/offline.json"

cosign sign-blob --yes --key env://COSIGN_PRIVATE_KEY --signing-config "$work/offline.json" \
  --bundle "$tarball$KEY_BUNDLE_SUFFIX" "$tarball" > /dev/null

if [ "${SIGN_DRY_RUN:-0}" = "1" ]; then
  echo "signed $tarball with the key only (dry run: no keyless signature)"
  exit 0
fi

env -u COSIGN_PRIVATE_KEY -u COSIGN_PASSWORD \
  cosign sign-blob --yes --bundle "$tarball$KEYLESS_BUNDLE_SUFFIX" "$tarball" > /dev/null

echo "signed $tarball with the key and keylessly"
