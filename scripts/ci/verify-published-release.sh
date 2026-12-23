#!/usr/bin/env bash
# Verifies the signature assets of a published release. Run from a checkout of the release tag.
#
#   verify-published-release.sh <tag> <dist-with-the-re-packed-tarball>
#
# A tag whose release workflow signs must carry every signature asset. A tag from before the
# signing passes with a notice, unless it carries some of the assets.
set -euo pipefail

# The switch is for the rehearsal; a published release needs all three proofs.
unset VERIFY_DRY_RUN

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/ci/release-signing-policy.sh
. "$here/release-signing-policy.sh"

tag="${1:?usage: verify-published-release.sh <tag> <dist>}"
dist="${2:?usage: verify-published-release.sh <tag> <dist>}"
root="$here/../.."

repack="$(release_tarball "$dist")"
name="$(basename "$repack")"
expected=(
  "$name" "$name.sha256" "$name$KEYLESS_BUNDLE_SUFFIX" "$name$KEY_BUNDLE_SUFFIX"
  "$name$PROVENANCE_BUNDLE_SUFFIX" "$PUBLIC_KEY_ASSET"
)

published="$(gh api "repos/${GH_REPO:?}/releases/tags/$tag" --jq '.assets[].name')"

if ! grep -qE '^[^#]*make sign-release' "$root/$RELEASE_WORKFLOW_PATH" \
  && ! grep -qE '\.sigstore\.json$|^cosign\.pub$' <<< "$published"; then
  echo "::notice::release $tag predates the signed releases, so it has no signature to verify"
  exit 0
fi

missing=()
for asset in "${expected[@]}"; do
  grep -qxF "$asset" <<< "$published" || missing+=("$asset")
done
if [ "${#missing[@]}" -ne 0 ]; then
  signing_error "release $tag lacks: ${missing[*]}"
fi

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
gh release download "$tag" --repo "$GH_REPO" --dir "$work"

cmp -s "$work/$PUBLIC_KEY_ASSET" "$root/config/cosign.pub" \
  || signing_error "the $PUBLIC_KEY_ASSET of release $tag is not the committed config/cosign.pub"
cmp -s "$work/$name" "$repack" || signing_error "the $name of release $tag is not the re-pack of the tag"

bash "$here/verify-release-signatures.sh" "$work" "$root/config/cosign.pub"

# The tarball is signed before its commit is pushed, so the provenance names the parent of the
# tagged commit. The raw commit still names its parent in a shallow checkout.
attested="$(jq -r '.dsseEnvelope.payload' "$work/$name$PROVENANCE_BUNDLE_SUFFIX" | base64 -d \
  | jq -r '.predicate.buildDefinition.resolvedDependencies[0].digest.gitCommit // ""')"
parent="$(git -C "$root" cat-file -p HEAD | sed -n '/^$/q; s/^parent //p')"
if [ -z "$attested" ] || [ "$attested" != "$parent" ]; then
  signing_error "the provenance of $name names commit '$attested', but the parent of $tag is '$parent'"
fi

echo "release $tag is signed, and its provenance names the source commit $parent"
