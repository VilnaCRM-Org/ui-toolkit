#!/usr/bin/env bash
# Verifies the ui-toolkit release that a consumer repository pins. Run by .github/actions/verify-release
# in the consumer's CI, from the root of the consumer's checkout.
#
#   verify-consumer-release.sh <package.json> <public-key> <checksums.json>
#
# 1. package.json pins exactly one release tarball URL of this repository.
# 2. The tarball behind it carries the key signature, the keyless signature and the provenance.
# 3. The committed digests are those of package.json and every build file in that signed tarball. The consumer's
#    `make lint-ui-toolkit` compares the installed files with the same digests, so together the two
#    prove that the installed files are the signed ones.
set -euo pipefail

# The switch is for the rehearsal in ui-toolkit; here it would skip two of the three proofs.
unset VERIFY_DRY_RUN

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/ci/release-signing-policy.sh
. "$here/release-signing-policy.sh"

usage='usage: verify-consumer-release.sh <package.json> <public-key> <checksums.json>'
manifest="${1:?$usage}"
public_key="${2:?$usage}"
checksums="${3:?$usage}"

for file in "$manifest" "$public_key" "$checksums"; do
  [ -s "$file" ] || signing_error "$file is missing or empty"
done

spec="$(jq -r '.dependencies["@vilnacrm/ui-toolkit"] // ""' "$manifest")"
base="https://github.com/$RELEASE_REPOSITORY/releases/download"
pattern='/v([0-9]+\.[0-9]+\.[0-9]+)/vilnacrm-ui-toolkit-([0-9]+\.[0-9]+\.[0-9]+)\.tgz$'
if ! [[ "$spec" =~ $pattern ]] \
  || [ "$spec" != "$base/v${BASH_REMATCH[1]}/vilnacrm-ui-toolkit-${BASH_REMATCH[1]}.tgz" ]; then
  signing_error "$manifest does not pin @vilnacrm/ui-toolkit to a stable release tarball of $RELEASE_REPOSITORY: '$spec'"
fi
version="${BASH_REMATCH[1]}"

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir "$work/dist" "$work/tree"
tarball="$work/dist/$(basename "$spec")"

download() {
  local code
  code="$(curl --silent --show-error --location --proto '=https' --tlsv1.2 --retry 3 \
    --output "$2" --write-out '%{http_code}' "$1")" || signing_error "$1 could not be downloaded"
  case "$code" in
    200) ;;
    404) rm -f "$2" ;;
    *) signing_error "$1 could not be downloaded (HTTP $code)" ;;
  esac
}

download "$spec" "$tarball"
[ -s "$tarball" ] || signing_error "release v$version has no tarball at $spec"
# A missing bundle is reported by the verifier, which names it.
for suffix in "$KEY_BUNDLE_SUFFIX" "$KEYLESS_BUNDLE_SUFFIX" "$PROVENANCE_BUNDLE_SUFFIX"; do
  download "$spec$suffix" "$tarball$suffix"
done

bash "$here/verify-release-signatures.sh" "$work/dist" "$public_key"

# jq -e reports only the last document, so a second one could hide the first.
jq -e -s 'length == 1' "$checksums" > /dev/null || signing_error "$checksums is not one JSON document"
if ! jq -e --arg version "$version" --arg url "$spec" \
  '.algorithm == "sha256" and .version == $version and .tarballUrl == $url' "$checksums" > /dev/null; then
  signing_error "$checksums is not for v$version, refresh it with 'make update-ui-toolkit'"
fi

# A line break inside a value could make one entry look like two rows of the list below.
jq -e '.artifacts | type == "array" and all(.[];
  (.sha256 | type == "string" and test("\\A[0-9a-f]{64}\\z"))
  and (.path | type == "string" and (test("[\\r\\n]") | not)))' "$checksums" > /dev/null \
  || signing_error "$checksums has an entry without a sha256 digest and a path of one line"

tar -xzof "$tarball" -C "$work/tree"
# Both lists are "<sha256>  <path>", sorted, so a changed, missing or extra file differs.
(cd "$work/tree/package" && find build package.json -type f -exec sha256sum {} +) | LC_ALL=C sort > "$work/signed"
jq -r '.artifacts[] | "\(.sha256)  \(.path)"' "$checksums" | LC_ALL=C sort > "$work/committed"
grep -q '  build/' "$work/signed" || signing_error "the signed tarball of v$version has no build files"

if ! diff "$work/signed" "$work/committed" > "$work/diff"; then
  head -n 20 "$work/diff" >&2
  signing_error "$checksums does not list the files of the signed v$version tarball"
fi

echo "@vilnacrm/ui-toolkit v$version is signed, and $checksums lists its $(wc -l < "$work/signed" | tr -d ' ') files"
