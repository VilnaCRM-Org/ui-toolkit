#!/usr/bin/env bash
# Installs the pinned cosign into a directory after checking its sha256.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/ci/release-signing-policy.sh
. "$here/release-signing-policy.sh"

dest="${1:?usage: install-cosign.sh <directory>}"

if [ "$(uname -s)-$(uname -m)" != "Linux-x86_64" ]; then
  signing_error "cosign is pinned for Linux x86_64 only, this is $(uname -s) $(uname -m)"
fi

download="$(mktemp)"
trap 'rm -f "$download"' EXIT
curl --fail --silent --show-error --location --proto '=https' --tlsv1.2 --retry 3 \
  --output "$download" \
  "https://github.com/sigstore/cosign/releases/download/v$COSIGN_VERSION/cosign-linux-amd64"

if [ "$(sha256sum < "$download" | cut -d' ' -f1)" != "$COSIGN_LINUX_AMD64_SHA256" ]; then
  signing_error "the cosign v$COSIGN_VERSION download does not match the pinned sha256"
fi

mkdir -p "$dest"
install -m 0755 "$download" "$dest/cosign"
printf 'installed cosign v%s in %s\n' "$COSIGN_VERSION" "$dest"
