#!/usr/bin/env bash
# Verifies the ui-toolkit release that a consumer repository pins. Run by .github/actions/verify-release
# in the consumer's CI, from the root of the consumer's checkout.
#
#   verify-consumer-release.sh <package.json> <public-key> <checksums.json> <bun.lock> [<archive-dir>]
#
# 1. package.json pins exactly one release tarball URL of this repository.
# 2. The tarball behind it carries the key signature, the keyless signature and the provenance.
# 3. bun.lock holds the hash of that signed tarball, and the pinned bun enforces it. So every
#    `bun install --frozen-lockfile`, in every job and image build, unpacks these bytes or fails.
# 4. The committed digests are those of package.json and every build file in that signed tarball. The
#    consumer's `make lint-ui-toolkit` compares the installed files with the same digests.
# With <archive-dir>, the verified tarball is left there, for a job that needs the file itself.
set -euo pipefail

# The switch is for the rehearsal in ui-toolkit; here it would skip two of the three proofs.
unset VERIFY_DRY_RUN

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/ci/release-signing-policy.sh
. "$here/release-signing-policy.sh"

usage='usage: verify-consumer-release.sh <package.json> <public-key> <checksums.json> <bun.lock> [<archive-dir>]'
manifest="${1:?$usage}"
public_key="${2:?$usage}"
checksums="${3:?$usage}"
lockfile="${4:?$usage}"
archive_dir="${5:-}"

for file in "$manifest" "$public_key" "$checksums" "$lockfile"; do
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

manager="$(jq -r '.packageManager // ""' "$manifest")"
if ! [[ "$manager" =~ ^bun@([0-9]+\.[0-9]+\.[0-9]+)$ ]] \
  || [ "$(printf '%s\n' "$CONSUMER_MIN_BUN" "${BASH_REMATCH[1]}" | sort -V | head -n 1)" != "$CONSUMER_MIN_BUN" ]; then
  signing_error "$manifest must pin packageManager to bun@$CONSUMER_MIN_BUN or newer, older ones ignore the hash in bun.lock: '$manager'"
fi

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

# Streamed, because bun uses the first of two equal keys and jq the last.
if ! jq -en --stream '[inputs | select(.[0][0] == "patchedDependencies"
  and (.[0][1] | tostring | startswith("@vilnacrm/ui-toolkit")))] == []' "$manifest" > /dev/null; then
  signing_error "$manifest patches @vilnacrm/ui-toolkit, so the installed files are not the signed ones"
fi

bash "$here/verify-release-signatures.sh" "$work/dist" "$public_key"

# bun.lock is JSON with trailing commas. The stream shows a repeated key, which jq would otherwise
# merge. Every entry that is the package, under its own name or another, must be the signed tarball.
# The position counts: bun reads the hash only as the third element and ignores it anywhere else.
locked="$(tr '\n' ' ' < "$lockfile" | sed -E 's/,([[:space:]]*[]}])/\1/g' | jq -r --stream '
  select(length == 2 and .[0][0] == "packages" and (.[0] | length) == 3)
  | .[0][1] as $name | .[0][2] as $position | .[1]
  | select($name == "@vilnacrm/ui-toolkit" or (tostring | startswith("@vilnacrm/ui-toolkit@")))
  | select($position != 1 or . != {})
  | "\($position) \(tojson)"')" \
  || signing_error "$lockfile could not be read"
# The digest as raw bytes, then base64, as bun writes it.
escaped="$(sha512sum "$tarball" | cut -d' ' -f1 | sed 's/../\\x&/g')"
# shellcheck disable=SC2059
integrity="sha512-$(printf "$escaped" | base64 -w0)"
if [ "$locked" != "0 \"@vilnacrm/ui-toolkit@$spec\""$'\n'"2 \"$integrity\"" ]; then
  signing_error "$lockfile does not lock @vilnacrm/ui-toolkit to the signed v$version tarball ($integrity), run 'bun install' with the pinned bun"
fi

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

if [ -n "$archive_dir" ]; then
  mkdir -p "$archive_dir"
  cp "$tarball" "$archive_dir/"
fi

echo "@vilnacrm/ui-toolkit v$version is signed, bun.lock locks it, and $checksums lists its $(wc -l < "$work/signed" | tr -d ' ') files"
