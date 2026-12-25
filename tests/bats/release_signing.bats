#!/usr/bin/env bats

# The signature contract of a release (S20.1, S20.2). cosign is a stub here, so every branch runs
# without Sigstore; `make test-release-signing` runs the same scripts with the real cosign.

load './test_helper.bash'

SCRIPTS="$PROJECT_ROOT/scripts/ci"
FIXTURES="$PROJECT_ROOT/tests/bats/fixtures/release-signing"
WORKFLOWS="$PROJECT_ROOT/.github/workflows"
TARBALL='vilnacrm-ui-toolkit-9.9.9.tgz'
PIN="https://github.com/VilnaCRM-Org/ui-toolkit/releases/download/v9.9.9/$TARBALL"
IDENTITY='https://github.com/VilnaCRM-Org/ui-toolkit/.github/workflows/autorelease.yml@refs/heads/main'
RELEASE_REF_ENV='VilnaCRM-Org/ui-toolkit/.github/workflows/autorelease.yml@refs/heads/main'

setup() {
  setup_stub_dir
  unset COSIGN_TRUSTED_ROOT GITHUB_WORKFLOW_REF SIGN_DRY_RUN VERIFY_DRY_RUN SIGN_DRY_RUN_PUBLIC_KEY
  export DIST="$BATS_TEST_TMPDIR/dist" ASIDE="$BATS_TEST_TMPDIR/aside"
  export COSIGN_PRIVATE_KEY='private-key-sentinel' COSIGN_PASSWORD='password-sentinel'
  export FAKE_PUBLIC_KEY="$PROJECT_ROOT/config/cosign.pub"
  mkdir -p "$DIST" "$ASIDE"
  cp "$FIXTURES/valid/$TARBALL" "$DIST/"
  create_cosign_stub
}

# FAKE_COSIGN_FAIL=<command>:<method> makes one call fail with FAKE_COSIGN_ERROR.
create_cosign_stub() {
  cat > "$STUB_BIN_DIR/cosign" <<'EOF'
#!/usr/bin/env bash
method=keyless
bundle=""
previous=""
for arg in "$@"; do
  [ "$arg" = "--key" ] && method=key
  [ "$previous" = "--bundle" ] && bundle="$arg"
  previous="$arg"
done
printf 'cosign[%s] %s\n' "${COSIGN_PRIVATE_KEY:+secret}" "$*" >> "${COMMAND_LOG:?}"
if [ "${FAKE_COSIGN_FAIL:-}" = "$1:$method" ]; then
  printf '%s\n' "${FAKE_COSIGN_ERROR:-Error: refused}" >&2
  exit 1
fi
case "$1" in
  public-key) cat "$FAKE_PUBLIC_KEY" ;;
  sign-blob) printf '{"messageSignature":{}}\n' > "$bundle" ;;
esac
EOF
  chmod +x "$STUB_BIN_DIR/cosign"
}

sign() { run bash "$SCRIPTS/sign-release-tarball.sh" "$DIST"; }
verify() { run bash "$SCRIPTS/verify-release-signatures.sh" "$DIST" "$@"; }

provenance() {
  local payload
  payload="$(printf '{"predicate":{"buildDefinition":{"resolvedDependencies":[{"digest":{"gitCommit":"%s"}}]}}}' "$1" | base64 | tr -d '\n')"
  printf '{"dsseEnvelope":{"payload":"%s"}}\n' "$payload"
}

add_bundles() {
  cp "$FIXTURES/valid/$TARBALL.key.sigstore.json" "$DIST/"
  cp "$FIXTURES/valid/$TARBALL.key.sigstore.json" "$DIST/$TARBALL.keyless.sigstore.json"
  provenance parent-commit > "$DIST/$TARBALL.provenance.sigstore.json"
}

@test "make sign-release and make verify-release call the scripts on the package directory" {
  run make -s -n -C "$PROJECT_ROOT" sign-release
  assert_output_contains 'scripts/ci/sign-release-tarball.sh'
  run make -s -n -C "$PROJECT_ROOT" verify-release
  assert_output_contains 'scripts/ci/verify-release-signatures.sh'
}

@test "the signer signs with the key offline, then keylessly without the secrets" {
  sign
  [ "$status" -eq 0 ]
  [ -s "$DIST/$TARBALL.key.sigstore.json" ]
  [ -s "$DIST/$TARBALL.keyless.sigstore.json" ]
  grep -qE "^cosign\[secret\] sign-blob --yes --key env://COSIGN_PRIVATE_KEY --signing-config [^ ]+ --bundle $DIST/$TARBALL.key.sigstore.json " "$COMMAND_LOG"
  grep -qxF "cosign[] sign-blob --yes --bundle $DIST/$TARBALL.keyless.sigstore.json $DIST/$TARBALL" "$COMMAND_LOG"
}

@test "the signer never prints a secret or passes it as an argument" {
  sign
  [[ "$output" != *sentinel* ]]
  run grep -F sentinel "$COMMAND_LOG"
  [ "$status" -eq 1 ]
}

@test "the signer refuses an empty key or password before it signs" {
  COSIGN_PRIVATE_KEY='' sign
  [ "$status" -eq 1 ]
  assert_output_contains 'COSIGN_PRIVATE_KEY is empty'
  COSIGN_PASSWORD='' sign
  [ "$status" -eq 1 ]
  assert_output_contains 'COSIGN_PASSWORD is empty'
  [ ! -s "$COMMAND_LOG" ]
}

@test "the signer refuses a key that cannot be opened or is not the committed one" {
  FAKE_COSIGN_FAIL=public-key:key sign
  [ "$status" -eq 1 ]
  assert_output_contains 'cannot be opened with COSIGN_PASSWORD'
  FAKE_PUBLIC_KEY="$FIXTURES/other.pub" sign
  [ "$status" -eq 1 ]
  assert_output_contains 'does not match the public key'
  run grep -F sign-blob "$COMMAND_LOG"
  [ "$status" -eq 1 ]
}

@test "the signer fails when either signature fails" {
  FAKE_COSIGN_FAIL=sign-blob:key sign
  [ "$status" -ne 0 ]
  FAKE_COSIGN_FAIL=sign-blob:keyless sign
  [ "$status" -ne 0 ]
}

@test "the signer and the verifier need exactly one tarball" {
  cp "$DIST/$TARBALL" "$DIST/other.tgz"
  sign
  [ "$status" -eq 1 ]
  assert_output_contains 'found 2'
  verify
  [ "$status" -eq 1 ]
  assert_output_contains 'found 2'
  mv "$DIST"/*.tgz "$ASIDE/"
  sign
  [ "$status" -eq 1 ]
  assert_output_contains 'found 0'
  verify
  [ "$status" -eq 1 ]
  assert_output_contains 'found 0'
}

@test "the dry-run switches are refused in the release workflow" {
  export GITHUB_WORKFLOW_REF="$RELEASE_REF_ENV"
  SIGN_DRY_RUN=1 SIGN_DRY_RUN_PUBLIC_KEY="$FAKE_PUBLIC_KEY" sign
  [ "$status" -eq 1 ]
  assert_output_contains 'SIGN_DRY_RUN is not allowed'
  VERIFY_DRY_RUN=1 verify
  [ "$status" -eq 1 ]
  assert_output_contains 'VERIFY_DRY_RUN is not allowed'
  [ ! -s "$COMMAND_LOG" ]
  run grep -E 'SIGN_DRY_RUN|VERIFY_DRY_RUN' "$WORKFLOWS/autorelease.yml" "$WORKFLOWS/release-provenance.yml"
  [ "$status" -eq 1 ]
}

@test "the dry run signs and verifies with the key only and says so" {
  SIGN_DRY_RUN=1 SIGN_DRY_RUN_PUBLIC_KEY="$FAKE_PUBLIC_KEY" sign
  [ "$status" -eq 0 ]
  [ ! -e "$DIST/$TARBALL.keyless.sigstore.json" ]
  VERIFY_DRY_RUN=1 verify
  [ "$status" -eq 0 ]
  assert_output_contains 'SKIPPED'
}

@test "the verifier checks the key, the exact signer and the provenance" {
  add_bundles
  verify
  [ "$status" -eq 0 ]
  local signer="--certificate-identity $IDENTITY --certificate-oidc-issuer https://token.actions.githubusercontent.com --certificate-github-workflow-repository VilnaCRM-Org/ui-toolkit --certificate-github-workflow-ref refs/heads/main --certificate-github-workflow-trigger push"
  grep -qE "verify-blob --key [^ ]*config/cosign.pub .*--bundle $DIST/$TARBALL.key.sigstore.json" "$COMMAND_LOG"
  grep -F -- "$signer" "$COMMAND_LOG" | grep -qF -- "--bundle $DIST/$TARBALL.keyless.sigstore.json"
  grep -F -- "$signer" "$COMMAND_LOG" | grep 'verify-blob-attestation .*--type slsaprovenance1' | grep -qF -- "--bundle $DIST/$TARBALL.provenance.sigstore.json"
  run grep -rnE 'certificate-(identity|oidc-issuer)-regexp' "$SCRIPTS"
  [ "$status" -eq 1 ]
}

@test "only the key signature ignores the transparency log" {
  add_bundles
  verify
  [ "$(grep -c 'insecure-ignore-tlog' "$COMMAND_LOG")" -eq 1 ]
}

@test "the verifier never trusts the public key inside the release" {
  add_bundles
  cp "$FIXTURES/other.pub" "$DIST/cosign.pub"
  verify
  [ "$status" -eq 0 ]
  run grep -F "$DIST/cosign.pub" "$COMMAND_LOG"
  [ "$status" -eq 1 ]
}

@test "the verifier takes another public key and a trusted root" {
  add_bundles
  COSIGN_TRUSTED_ROOT="$FIXTURES/release.pub" verify "$FIXTURES/release.pub"
  [ "$status" -eq 0 ]
  grep -qF "verify-blob --key $FIXTURES/release.pub" "$COMMAND_LOG"
  [ "$(grep -c -- "--trusted-root $FIXTURES/release.pub" "$COMMAND_LOG")" -eq 2 ]
  verify "$BATS_TEST_TMPDIR/none.pub"
  [ "$status" -eq 1 ]
  assert_output_contains 'none.pub'
}

@test "the verifier names each missing or empty bundle" {
  local suffix
  for suffix in key keyless provenance; do
    add_bundles
    : > "$DIST/$TARBALL.$suffix.sigstore.json"
    verify
    [ "$status" -eq 1 ]
    assert_output_contains "is not signed: the bundle $TARBALL.$suffix.sigstore.json is missing"
  done
}

@test "the verifier tells a foreign key, a changed tarball, a foreign signer and an outage apart" {
  add_bundles
  export FAKE_COSIGN_FAIL=verify-blob:key
  verify
  [ "$status" -eq 1 ]
  assert_output_contains 'key mismatch with'

  cp "$FIXTURES/tampered/$TARBALL" "$DIST/$TARBALL"
  verify
  [ "$status" -eq 1 ]
  assert_output_contains 'the tarball is not the one that was signed'

  cp "$FIXTURES/valid/$TARBALL" "$DIST/$TARBALL"
  export FAKE_COSIGN_FAIL=verify-blob:keyless
  FAKE_COSIGN_ERROR='Error: failed to verify certificate identity: no matching CertificateIdentity found' verify
  [ "$status" -eq 1 ]
  assert_output_contains 'identity mismatch'

  FAKE_COSIGN_ERROR='Error: tuf refresh failed: TUF: dial tcp: i/o timeout' verify
  [ "$status" -eq 1 ]
  assert_output_contains 'Sigstore is not reachable'

  export FAKE_COSIGN_FAIL=verify-blob-attestation:keyless
  FAKE_COSIGN_ERROR='Error: provided artifact digests do not match digests in statement' verify
  [ "$status" -eq 1 ]
  assert_output_contains 'the tarball is not the one'
}

@test "an old signed tarball under the name of a new version fails" {
  local renamed='vilnacrm-ui-toolkit-9.9.10.tgz' file
  add_bundles
  for file in "$DIST"/*; do
    mv "$file" "${file/"$TARBALL"/"$renamed"}"
  done
  verify
  [ "$status" -eq 1 ]
  assert_output_contains "$renamed: version mismatch, the signed tarball holds @vilnacrm/ui-toolkit 9.9.9"
}

@test "the provenance does not count as the keyless signature" {
  add_bundles
  cp "$DIST/$TARBALL.provenance.sigstore.json" "$DIST/$TARBALL.keyless.sigstore.json"
  verify
  [ "$status" -eq 1 ]
  assert_output_contains 'the bundle holds no signature of the tarball'
}

@test "the committed public key is a public key and nothing else" {
  [ "$(head -n 1 "$PROJECT_ROOT/config/cosign.pub")" = '-----BEGIN PUBLIC KEY-----' ]
  [ "$(tail -n 1 "$PROJECT_ROOT/config/cosign.pub")" = '-----END PUBLIC KEY-----' ]
  run grep -rlF 'PRIVATE KEY-----' "$PROJECT_ROOT/config" "$FIXTURES"
  [ "$status" -eq 1 ]
}

curl_stub() {
  cat > "$STUB_BIN_DIR/curl" <<'EOF'
#!/usr/bin/env bash
printf 'curl %s\n' "$*" >> "${COMMAND_LOG:?}"
out=""
previous=""
for arg in "$@"; do
  case "$previous" in --output | -o) out="$arg" ;; esac
  previous="$arg"
done
file="${REMOTE:?}/$(basename "$previous")"
[ -z "${FAKE_CURL_EXIT:-}" ] || exit "$FAKE_CURL_EXIT"
if [ -f "$file" ]; then
  cp "$file" "$out"
  printf '%s' "${FAKE_HTTP_CODE:-200}"
else
  printf 'Not Found' > "$out"
  printf '404'
fi
EOF
  chmod +x "$STUB_BIN_DIR/curl"
}

@test "cosign is installed only when the download has the pinned sha256" {
  export REMOTE="$BATS_TEST_TMPDIR/remote"
  mkdir -p "$REMOTE" "$BATS_TEST_TMPDIR/copy"
  curl_stub
  printf '#!/bin/sh\n[ "$1" = "-s" ] && echo Linux || echo x86_64\n' > "$STUB_BIN_DIR/uname"
  chmod +x "$STUB_BIN_DIR/uname"
  printf 'evil' > "$REMOTE/cosign-linux-amd64"
  run bash "$SCRIPTS/install-cosign.sh" "$BATS_TEST_TMPDIR/tools"
  [ "$status" -eq 1 ]
  assert_output_contains 'sha256'
  [ ! -e "$BATS_TEST_TMPDIR/tools/cosign" ]
  grep -qF 'https://github.com/sigstore/cosign/releases/download/v3.1.6/cosign-linux-amd64' "$COMMAND_LOG"

  cp "$SCRIPTS/install-cosign.sh" "$BATS_TEST_TMPDIR/copy/"
  sed "s/318a99ade4156a0c4113aa983b46c0a0830fa7896a096c63121ee47b610a94c6/$(printf 'evil' | sha256sum | cut -d' ' -f1)/" \
    "$SCRIPTS/release-signing-policy.sh" > "$BATS_TEST_TMPDIR/copy/release-signing-policy.sh"
  run bash "$BATS_TEST_TMPDIR/copy/install-cosign.sh" "$BATS_TEST_TMPDIR/tools"
  [ "$status" -eq 0 ]
  [ -x "$BATS_TEST_TMPDIR/tools/cosign" ]
}

@test "cosign is not installed on a platform without a pin" {
  printf '#!/bin/sh\necho Darwin\n' > "$STUB_BIN_DIR/uname"
  chmod +x "$STUB_BIN_DIR/uname"
  run bash "$SCRIPTS/install-cosign.sh" "$BATS_TEST_TMPDIR/tools"
  [ "$status" -eq 1 ]
  [ ! -e "$BATS_TEST_TMPDIR/tools/cosign" ]
}

# --- the consumer step ---------------------------------------------------------------------------

integrity() {
  echo "sha512-$(python3 -I -c 'import base64,hashlib,sys
print(base64.b64encode(hashlib.sha512(open(sys.argv[1],"rb").read()).digest()).decode())' "$1")"
}

# A bun.lock as bun writes it, trailing commas included. Arguments: name, URL, hash, more entries.
lock() {
  cat <<EOF
{
  "lockfileVersion": 1,
  "workspaces": {
    "": {
      "dependencies": {
        "@vilnacrm/ui-toolkit": "$2",
      },
    },
  },
  "packages": {
    "react": ["react@19.3.0", "", {}, "sha512-AAAA=="],

    "$1": ["@vilnacrm/ui-toolkit@$2", { "peerDependencies": { "react": "^19.0.0" } }, "$3"],
${4:-}
  }
}
EOF
}

consumer() {
  export REMOTE="$BATS_TEST_TMPDIR/remote" APP="$BATS_TEST_TMPDIR/app"
  mkdir -p "$REMOTE" "$APP"
  add_bundles
  cp "$DIST"/* "$REMOTE/"
  curl_stub
  cp "$FIXTURES/release.pub" "$APP/cosign.pub"
  printf '{"packageManager":"bun@1.4.4","dependencies":{"@vilnacrm/ui-toolkit":"%s"}}\n' "$PIN" > "$APP/package.json"
  lock "@vilnacrm/ui-toolkit" "$PIN" "$(integrity "$FIXTURES/valid/$TARBALL")" > "$APP/bun.lock"
  mkdir -p "$BATS_TEST_TMPDIR/unpacked"
  tar -xzf "$FIXTURES/valid/$TARBALL" -C "$BATS_TEST_TMPDIR/unpacked"
  (cd "$BATS_TEST_TMPDIR/unpacked/package" && find build package.json -type f | sort | while read -r file; do
    printf '%s %s\n' "$file" "$(sha256sum "$file" | cut -d' ' -f1)"
  done) | jq -Rn --arg url "$PIN" '{algorithm:"sha256",version:"9.9.9",tarballUrl:$url,
    artifacts:[inputs | split(" ") | {path:.[0],sha256:.[1]}]}' > "$APP/checksums.json"
}

verify_consumer() {
  run bash "$SCRIPTS/verify-consumer-release.sh" "$APP/package.json" "$APP/cosign.pub" "$APP/checksums.json" \
    "$APP/bun.lock" "$APP/archive"
}

# Runs the check with a changed copy of the good digests file.
verify_consumer_with() {
  cp "$APP/checksums.json" "$ASIDE/good.json"
  jq "$1" "$ASIDE/good.json" > "$APP/checksums.json"
  verify_consumer
  cp "$ASIDE/good.json" "$APP/checksums.json"
  [ "$status" -eq 1 ]
}

@test "a consumer that pins a signed release passes" {
  consumer
  jq -e '[.artifacts[].path] | index("package.json")' "$APP/checksums.json"
  verify_consumer
  [ "$status" -eq 0 ]
  grep -qF "verify-blob --key $APP/cosign.pub" "$COMMAND_LOG"
  cmp "$APP/archive/$TARBALL" "$FIXTURES/valid/$TARBALL"
}

@test "a consumer fails when bun.lock does not hold the hash of the signed tarball" {
  consumer
  local name='@vilnacrm/ui-toolkit' good entry
  good="$(integrity "$FIXTURES/valid/$TARBALL")"
  entry="[\"$name@$PIN\", {}, \"$good\"],"
  verify_lock() {
    lock "$@" > "$APP/bun.lock"
    verify_consumer
    [ "$status" -eq 1 ]
    assert_output_contains 'bun.lock does not lock @vilnacrm/ui-toolkit to the signed v9.9.9 tarball'
    [ ! -e "$APP/archive" ]
  }
  verify_lock "$name" "$PIN" "$(integrity "$FIXTURES/tampered/$TARBALL")"
  verify_lock "$name" "$PIN" ''
  # bun ignores a hash that is not the third element, and then installs anything.
  local filler
  for filler in null '{}' '[]' 5 false '"x"'; do
    lock "$name" "$PIN" "$good" | sed "s#, \"$good\"#, $filler&#" > "$APP/bun.lock"
    grep -qF "$filler, \"$good\"" "$APP/bun.lock"
    verify_consumer
    [ "$status" -eq 1 ]
    assert_output_contains 'bun.lock does not lock'
  done
  verify_lock "$name" "https://evil.example/$TARBALL" "$good"
  verify_lock other "$PIN" "$good"
  # A second entry, under the same name or nested below another package.
  verify_lock "$name" "https://evil.example/$TARBALL" sha512-x "    \"$name\": $entry"
  verify_lock "$name" "$PIN" "$good" "    \"x/$name\": [\"$name@https://evil.example/t.tgz\", {}, \"$good\"],"
}

@test "a consumer fails when bun.lock has no hash, or cannot be read" {
  consumer
  sed -i "s/, \"sha512-[^\"]*\"\],\$/],/" "$APP/bun.lock"
  run grep -c sha512 "$APP/bun.lock"
  [ "$output" = 0 ]
  verify_consumer
  [ "$status" -eq 1 ]
  assert_output_contains 'bun.lock does not lock'
  echo '{ "packages": {' > "$APP/bun.lock"
  verify_consumer
  [ "$status" -eq 1 ]
  assert_output_contains 'bun.lock could not be read'
}

@test "a consumer must pin a bun that enforces the hash in bun.lock" {
  consumer
  local manager
  for manager in bun@1.3.5 bun@1.4.3 bun@0.9.0 npm@11.0.0 bun@latest ''; do
    jq --arg m "$manager" '.packageManager = $m' "$APP/package.json" > "$ASIDE/package.json"
    run bash "$SCRIPTS/verify-consumer-release.sh" "$ASIDE/package.json" "$APP/cosign.pub" \
      "$APP/checksums.json" "$APP/bun.lock"
    [ "$status" -eq 1 ]
    assert_output_contains 'must pin packageManager to bun@1.4.4 or newer'
  done
  for manager in bun@1.4.4 bun@1.10.0 bun@2.0.0; do
    jq --arg m "$manager" '.packageManager = $m' "$APP/package.json" > "$ASIDE/package.json"
    run bash "$SCRIPTS/verify-consumer-release.sh" "$ASIDE/package.json" "$APP/cosign.pub" \
      "$APP/checksums.json" "$APP/bun.lock"
    [ "$status" -eq 0 ]
  done
}

@test "a consumer cannot patch the signed package" {
  consumer
  cp "$APP/package.json" "$ASIDE/package.json"
  local patch='"patchedDependencies":{"@vilnacrm/ui-toolkit@9.9.9":"x.patch"}' keys
  # Of two equal keys bun uses the first one.
  for keys in "$patch" "$patch,\"patchedDependencies\":{}" "$patch,\"patchedDependencies\":null"; do
    sed "s#^{#{$keys,#" "$ASIDE/package.json" > "$APP/package.json"
    verify_consumer
    [ "$status" -eq 1 ]
    assert_output_contains 'patches @vilnacrm/ui-toolkit'
  done
  sed 's#^{#{"patchedDependencies":{"react@19.3.0":"x.patch"},#' "$ASIDE/package.json" > "$APP/package.json"
  verify_consumer
  [ "$status" -eq 0 ]
}

# The real bun, because the whole check rests on this behaviour.
@test "bun refuses to install a tarball that is not the one in bun.lock" {
  local app="$BATS_TEST_TMPDIR/bun-app"
  mkdir "$app"
  cp "$FIXTURES/valid/$TARBALL" "$app/t.tgz"
  echo '{"name":"app","dependencies":{"@vilnacrm/ui-toolkit":"./t.tgz"}}' > "$app/package.json"
  export BUN_INSTALL_CACHE_DIR="$BATS_TEST_TMPDIR/bun-cache"
  (cd "$app" && bun install --ignore-scripts)
  grep -qF "$(integrity "$app/t.tgz")" "$app/bun.lock"

  mv "$app/node_modules" "$BATS_TEST_TMPDIR/first-install"
  export BUN_INSTALL_CACHE_DIR="$BATS_TEST_TMPDIR/bun-cache-2"
  cp "$FIXTURES/tampered/$TARBALL" "$app/t.tgz"
  cd "$app"
  run bun install --frozen-lockfile --ignore-scripts
  [ "$status" -ne 0 ]
  assert_output_contains 'Integrity check failed'
  [ ! -e "$app/node_modules/@vilnacrm/ui-toolkit" ]
}

@test "a consumer cannot switch the keyless check and the provenance off" {
  consumer
  VERIFY_DRY_RUN=1 FAKE_COSIGN_FAIL=verify-blob:keyless verify_consumer
  [ "$status" -eq 1 ]
  [[ "$output" != *SKIPPED* ]]
}

@test "a consumer that pins an unsigned release fails and learns which bundle is missing" {
  consumer
  mv "$REMOTE/$TARBALL.key.sigstore.json" "$ASIDE/"
  verify_consumer
  [ "$status" -eq 1 ]
  assert_output_contains "is not signed: the bundle $TARBALL.key.sigstore.json is missing"
}

@test "a consumer fails on a tampered tarball" {
  consumer
  cp "$FIXTURES/tampered/$TARBALL" "$REMOTE/$TARBALL"
  FAKE_COSIGN_FAIL=verify-blob:key verify_consumer
  [ "$status" -eq 1 ]
  assert_output_contains 'the tarball is not the one that was signed'
}

@test "a consumer fails when a committed digest is wrong, missing or extra" {
  consumer
  verify_consumer_with '.artifacts[0].sha256 = "00"'
  verify_consumer_with '.artifacts[0].path = "build/other.mjs"'
  verify_consumer_with '.artifacts = []'
  verify_consumer_with 'del(.artifacts[] | select(.path == "package.json"))'
  verify_consumer_with '.artifacts += [{path:"build/extra.mjs",sha256:"00"}]'
}

@test "a consumer cannot hide one digest entry inside another" {
  consumer
  # Both lists print the same rows, so only the shape of the entries shows it.
  verify_consumer_with '.artifacts |= ([{path:.[1].path, sha256:"\(.[0].sha256)  \(.[0].path)\n\(.[1].sha256)"}] + .[2:])'
  assert_output_contains 'an entry without a sha256 digest and a path of one line'
  verify_consumer_with '.artifacts |= ([{sha256:.[0].sha256, path:"\(.[0].path)\n\(.[1].sha256)  \(.[1].path)"}] + .[2:])'
  assert_output_contains 'an entry without a sha256 digest and a path of one line'
  verify_consumer_with '(.artifacts |= [.[0] | .sha256 += "\n"]), (.artifacts |= .[1:])'
  assert_output_contains 'is not one JSON document'
  verify_consumer_with '.artifacts[0].sha256 += "\n"'
  assert_output_contains 'an entry without a sha256 digest and a path of one line'
}

@test "a consumer fails when the digests are for another version, URL or algorithm" {
  consumer
  verify_consumer_with '.version = "9.9.8"'
  verify_consumer_with '.tarballUrl = "x"'
  verify_consumer_with '.algorithm = "md5"'
}

@test "a consumer may pin only a stable release tarball of this repository" {
  consumer
  local spec
  for spec in '' '^9.9.9' 'github:VilnaCRM-Org/ui-toolkit#main' "${PIN/VilnaCRM-Org/evil}" \
    "${PIN/v9.9.9/v9.9.8}" "${PIN/https/http}" "${PIN//9.9.9/9.9.9-rc.1}" "https://evil.example/$PIN"; do
    jq -n --arg s "$spec" '{packageManager:"bun@1.4.4",dependencies:{"@vilnacrm/ui-toolkit":$s}}' > "$APP/package.json"
    verify_consumer
    [ "$status" -eq 1 ]
  done
  [ ! -s "$COMMAND_LOG" ]
}

@test "a consumer fails closed on a missing file, a missing tarball or a failed download" {
  consumer
  FAKE_HTTP_CODE=500 verify_consumer
  [ "$status" -eq 1 ]
  FAKE_CURL_EXIT=6 verify_consumer
  [ "$status" -eq 1 ]
  mv "$REMOTE/$TARBALL" "$ASIDE/"
  verify_consumer
  [ "$status" -eq 1 ]
  mv "$ASIDE/$TARBALL" "$REMOTE/"
  mv "$APP/cosign.pub" "$ASIDE/"
  verify_consumer
  [ "$status" -eq 1 ]
  assert_output_contains 'cosign.pub'
}

@test "the composite action passes its inputs through the environment and needs no token" {
  local action="$PROJECT_ROOT/.github/actions/verify-release/action.yml"
  grep -qF 'using: composite' "$action"
  grep -qF 'install-cosign.sh' "$action"
  grep -qF 'verify-consumer-release.sh' "$action"
  grep -qF 'value: ${{ steps.verify.outputs.archive }}' "$action"
  [ "$(grep -v 'steps.verify.outputs.archive' "$action" | grep -c '\${{')" -eq "$(grep -cE '^ +[A-Z_]+: \$\{\{ inputs\.[a-z-]+ \}\}$' "$action")" ]
  run grep -iE 'github\.token|secrets\.' "$action"
  [ "$status" -eq 1 ]
}

@test "the composite action fails when the check fails, and hands over the verified tarball" {
  local action="$PROJECT_ROOT/.github/actions/verify-release/action.yml" archive
  run grep -E 'continue-on-error|\|\| ' "$action"
  [ "$status" -eq 1 ]
  consumer
  # The script of the last step, run as the runner does.
  sed -n '/^      run: |$/,$p' "$action" | sed '1d; s/^        //' > "$BATS_TEST_TMPDIR/step.sh"
  grep -q 'set -euo pipefail' "$BATS_TEST_TMPDIR/step.sh"
  run_action() {
    : > "$BATS_TEST_TMPDIR/output"
    GITHUB_ACTION_PATH="$PROJECT_ROOT/.github/actions/verify-release" RUNNER_TEMP="$BATS_TEST_TMPDIR" \
      GITHUB_OUTPUT="$BATS_TEST_TMPDIR/output" MANIFEST="$APP/package.json" PUBLIC_KEY="$APP/cosign.pub" \
      CHECKSUMS="$APP/checksums.json" LOCKFILE="$APP/bun.lock" run bash "$BATS_TEST_TMPDIR/step.sh"
  }
  run_action
  [ "$status" -eq 0 ]
  run_action
  [ "$status" -eq 0 ]
  [ "$(wc -l < "$BATS_TEST_TMPDIR/output")" -eq 1 ]
  archive="$(sed 's/^archive=//' "$BATS_TEST_TMPDIR/output")"
  cmp "$archive" "$FIXTURES/valid/$TARBALL"

  lock '@vilnacrm/ui-toolkit' "$PIN" sha512-x > "$APP/bun.lock"
  run_action
  [ "$status" -eq 1 ]
  [ ! -s "$BATS_TEST_TMPDIR/output" ]
}

# --- the published release -----------------------------------------------------------------------

published() {
  export TREE="$BATS_TEST_TMPDIR/tree" ASSETS="$BATS_TEST_TMPDIR/assets" GH_REPO='VilnaCRM-Org/ui-toolkit'
  mkdir -p "$TREE/scripts/ci" "$TREE/config" "$TREE/.github/workflows" "$ASSETS"
  cp "$SCRIPTS"/{release-signing-policy,verify-release-signatures,verify-published-release}.sh "$TREE/scripts/ci/"
  cp "$PROJECT_ROOT/config/cosign.pub" "$TREE/config/"
  printf '        run: make sign-release\n' > "$TREE/.github/workflows/autorelease.yml"
  add_bundles
  cp "$DIST"/* "$PROJECT_ROOT/config/cosign.pub" "$ASSETS/"
  : > "$ASSETS/$TARBALL.sha256"
  cat > "$STUB_BIN_DIR/gh" <<'EOF'
#!/usr/bin/env bash
printf 'gh %s\n' "$*" >> "${COMMAND_LOG:?}"
[ -z "${FAKE_GH_EXIT:-}" ] || exit "$FAKE_GH_EXIT"
if [ "$1" = api ]; then
  ls "$ASSETS"
  exit 0
fi
previous=""
for arg in "$@"; do
  case "$previous" in --dir | -D) cp "$ASSETS"/* "$arg/" ;; esac
  previous="$arg"
done
EOF
  cat > "$STUB_BIN_DIR/git" <<'EOF'
#!/usr/bin/env bash
printf 'tree t\nparent %s\nauthor a\n\nparent fake-in-message\n' "${FAKE_PARENT:-parent-commit}"
EOF
  chmod +x "$STUB_BIN_DIR/gh" "$STUB_BIN_DIR/git"
}

verify_published() { run bash "$TREE/scripts/ci/verify-published-release.sh" v9.9.9 "$DIST"; }

@test "a published signed release passes and its provenance names the parent of the tag" {
  published
  verify_published
  [ "$status" -eq 0 ]
  assert_output_contains 'parent-commit'
}

@test "a published release fails when the provenance names another commit" {
  published
  FAKE_PARENT=other verify_published
  [ "$status" -eq 1 ]
  assert_output_contains 'parent-commit'
}

@test "a published signed release fails for each missing asset" {
  published
  local asset
  for asset in "$TARBALL.sha256" "$TARBALL.key.sigstore.json" "$TARBALL.keyless.sigstore.json" \
    "$TARBALL.provenance.sigstore.json" cosign.pub; do
    mv "$ASSETS/$asset" "$ASIDE/"
    verify_published
    [ "$status" -eq 1 ]
    assert_output_contains "$asset"
    mv "$ASIDE/$asset" "$ASSETS/"
  done
}

@test "a release from before the signing passes only without any signature asset" {
  published
  printf '# no signing step yet\n' > "$TREE/.github/workflows/autorelease.yml"
  mv "$ASSETS/$TARBALL.key.sigstore.json" "$ASIDE/"
  verify_published
  [ "$status" -eq 1 ]
  mv "$ASSETS"/*.sigstore.json "$ASSETS/cosign.pub" "$ASIDE/"
  verify_published
  [ "$status" -eq 0 ]
}

@test "a published release fails on a foreign public key, other bytes or an API error" {
  published
  cp "$FIXTURES/other.pub" "$ASSETS/cosign.pub"
  verify_published
  [ "$status" -eq 1 ]
  assert_output_contains 'cosign.pub'
  cp "$PROJECT_ROOT/config/cosign.pub" "$ASSETS/cosign.pub"
  cp "$FIXTURES/tampered/$TARBALL" "$ASSETS/$TARBALL"
  verify_published
  [ "$status" -eq 1 ]
  FAKE_GH_EXIT=1 verify_published
  [ "$status" -ne 0 ]
}

@test "release provenance verifies the published signatures after the re-pack check" {
  local repack signatures
  repack="$(grep -nF 'verify-release-asset.sh' "$WORKFLOWS/release-provenance.yml" | head -n 1 | cut -d: -f1)"
  signatures="$(grep -nF 'verify-published-release.sh "$RELEASE_TAG" dist' "$WORKFLOWS/release-provenance.yml" | cut -d: -f1)"
  [ "$repack" -lt "$signatures" ]
}

# Runs the first step of the daily check, taken from the workflow, with FAKE_ASSETS on the release.
daily_check() {
  awk '/^      - name: / { step++ } step == 1 && inside { print } step == 1 && /^        run: \|/ { inside = 1 }' \
    "$WORKFLOWS/release-asset-check.yml" > "$BATS_TEST_TMPDIR/daily.sh"
  grep -q 'set -euo pipefail' "$BATS_TEST_TMPDIR/daily.sh"
  cat > "$STUB_BIN_DIR/gh" <<'EOF'
#!/usr/bin/env bash
case "$*" in
  *contents/*) printf '%s\n' "$FAKE_WORKFLOW" ;;
  *releases/tags/*) printf '%s\n' $FAKE_ASSETS | jq -Rn '{assets:[inputs | {name:.}]}' ;;
  *tags*) echo v9.9.9 ;;
esac
EOF
  chmod +x "$STUB_BIN_DIR/gh"
  REPO=VilnaCRM-Org/ui-toolkit WORKFLOW=.github/workflows/autorelease.yml RUNNER_TEMP="$BATS_TEST_TMPDIR" \
    run bash "$BATS_TEST_TMPDIR/daily.sh"
}

@test "the daily asset check fails for each missing signature asset of a signed release" {
  local asset all="$TARBALL $TARBALL.sha256 $TARBALL.keyless.sigstore.json $TARBALL.key.sigstore.json $TARBALL.provenance.sigstore.json cosign.pub"
  export FAKE_WORKFLOW='        run: make sign-release' FAKE_ASSETS="$all"
  daily_check
  [ "$status" -eq 0 ]
  for asset in $all; do
    FAKE_ASSETS="$(printf '%s\n' $all | grep -vxF "$asset" | tr '\n' ' ')" daily_check
    [ "$status" -eq 1 ]
    assert_output_contains "$asset"
  done
}

@test "the daily asset check accepts a release from before the signing" {
  export FAKE_WORKFLOW='# make sign-release comes later' FAKE_ASSETS="$TARBALL"
  daily_check
  [ "$status" -eq 0 ]
  assert_output_contains 'predates the signed releases'
}

@test "every pull request rehearses the signing without a secret or an OIDC token" {
  local workflow="$WORKFLOWS/release-signing.yml"
  grep -qF 'run: make test-release-signing' "$workflow"
  run grep -E 'secrets\.|id-token|paths:|environment:' "$workflow"
  [ "$status" -eq 1 ]
}
