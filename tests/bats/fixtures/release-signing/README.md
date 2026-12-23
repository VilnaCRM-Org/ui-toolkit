# Release signing fixtures

Real output of cosign v3.1.6 over a sample tarball, made with a throwaway key whose private half was
deleted. `make test-release-signing` runs the verifier over them. `crm` and `website` may copy the
directory to test their own check.

| Directory  | Public key    | Expected result                                     |
| ---------- | ------------- | --------------------------------------------------- |
| `valid`    | `release.pub` | Passes                                              |
| `valid`    | `other.pub`   | Fails: `key mismatch`                               |
| `unsigned` | `release.pub` | Fails: `is not signed: the bundle ... is missing`   |
| `tampered` | `release.pub` | Fails: `the tarball is not the one that was signed` |

They cover the key signature only (`VERIFY_DRY_RUN=1`): a keyless signature needs the identity of a
workflow run, so `tests/bats/release_signing.bats` stubs it.
