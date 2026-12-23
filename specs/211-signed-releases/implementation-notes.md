# Implementation notes - Signed releases and consumer bumps (E20)

What the implementation of 2026-12-23 found outdated in this bundle, and where it departs from it.
The other files stay as they were reviewed; their hashes are in [run-summary.md](run-summary.md).

## Outdated

| Bundle says                                                | State on 2026-12-23                               |
| ---------------------------------------------------------- | ------------------------------------------------- |
| The organisation key of S6.2 is pending                    | It exists; `config/cosign.pub` is its public half |
| The key becomes an organisation secret                     | A secret of the main-only environment `publish`   |
| The platform discovers services by repository topic        | By tenant catalog and `deploy/chart/release.yaml` |
| `bun.lock` holds no integrity hash for a tarball           | Newer bun versions write one                      |
| `crm` is on React 18.3 and MUI 7 (`CONSUMING.md`)          | React 19 and MUI 9                                |
| `release provenance` replaces the asset (README, ADR 0005) | It compares and never modifies a release          |

## Departures

- **Release workflow.** `autorelease.yml` is not edited here: another pull request (issue #370)
  changes it, and signing without the key would block every release. The change is a tested patch in
  the pull request text, to apply once the key is installed.
- **Build job.** In that patch the build job loses the App token and its write permission, because
  it runs package code. Only the publish job mints the token.
- **Provenance check.** cosign verifies it (`verify-blob-attestation`), so a consumer needs neither
  `gh` nor a token.
- **Public key default.** The verifier defaults to the committed key, never to the copy beside the
  tarball.
- **First signed version.** No version constant: a tag is signed when its own release workflow
  signs.
- **Rehearsal.** It has its own workflow, `release-signing.yml`, because the release dry run must
  mirror the build job step by step.
- **Wrong-identity fixture.** There is none: a real one needs a workflow run of another repository.
  Bats stubs the case, and it was checked by hand with the real provenance of `v0.8.0`.
- **Consumer step.** One composite action instead of a copied script; copying stays possible.
- **Preset.** It reads `github-releases` and changes a URL, not a digest, so
  `github-release-attachments` is not needed. The Renovate validator runs in a path-filtered
  workflow, because its image has 1.9 GB.
