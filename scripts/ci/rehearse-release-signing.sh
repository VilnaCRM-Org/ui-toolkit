#!/usr/bin/env bash
# Signs a sample tarball with a throwaway key through the release scripts and the pinned cosign, and
# proves that the verifier rejects an unsigned, a changed and a foreign one. Needs no secret and no
# Sigstore service, so it cannot cover the keyless signature.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

if [ -z "${COSIGN_BIN_DIR:-}" ]; then
  COSIGN_BIN_DIR="$work/bin"
  bash "$here/install-cosign.sh" "$COSIGN_BIN_DIR"
fi
export PATH="$COSIGN_BIN_DIR:$PATH"

COSIGN_PASSWORD="$(od -An -N16 -tx1 /dev/urandom | tr -d ' \n')"
export COSIGN_PASSWORD
for key in release other; do
  cosign generate-key-pair --output-key-prefix "$work/$key" 2> /dev/null
done

tarball=vilnacrm-ui-toolkit-0.0.0.tgz
mkdir -p "$work/package" "$work/signed"
printf '{"name":"@vilnacrm/ui-toolkit","version":"0.0.0"}\n' > "$work/package/package.json"
tar -czf "$work/signed/$tarball" -C "$work" package

COSIGN_PRIVATE_KEY="$(cat "$work/release.key")" SIGN_DRY_RUN=1 SIGN_DRY_RUN_PUBLIC_KEY="$work/release.pub" \
  bash "$here/sign-release-tarball.sh" "$work/signed"

verify() {
  VERIFY_DRY_RUN=1 bash "$here/verify-release-signatures.sh" "$1" "$2" 2>&1
}

expect_rejection() {
  local message="$1" output
  if output="$(verify "$2" "$3")"; then
    echo "::error::the verifier accepted a tarball it must reject: $message" >&2
    exit 1
  fi
  if ! grep -qF "$message" <<< "$output"; then
    printf '%s\n::error::expected the rejection to say: %s\n' "$output" "$message" >&2
    exit 1
  fi
  echo "rejected as expected: $message"
}

verify "$work/signed" "$work/release.pub"

cp -r "$work/signed" "$work/unsigned"
rm "$work/unsigned/$tarball.key.sigstore.json"
expect_rejection 'is not signed: the bundle' "$work/unsigned" "$work/release.pub"

cp -r "$work/signed" "$work/tampered"
printf 'x' >> "$work/tampered/$tarball"
expect_rejection 'the tarball is not the one that was signed' "$work/tampered" "$work/release.pub"

expect_rejection 'key mismatch with' "$work/signed" "$work/other.pub"

fixtures="$here/../../tests/bats/fixtures/release-signing"
verify "$fixtures/valid" "$fixtures/release.pub"
expect_rejection 'key mismatch with' "$fixtures/valid" "$fixtures/other.pub"
expect_rejection 'is not signed: the bundle' "$fixtures/unsigned" "$fixtures/release.pub"
expect_rejection 'the tarball is not the one that was signed' "$fixtures/tampered" "$fixtures/release.pub"

echo "release signing rehearsal passed"
