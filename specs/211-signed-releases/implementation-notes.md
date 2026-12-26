# Implementation notes - Signed releases and consumer bumps (E20)

What the implementation of 2026-12-23 to 2026-12-25 found outdated in this bundle, and where it
departs from it.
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

- **Release workflow.** It signs from the change that also moves the App key to `org-deploy-app`
  (issue #370). Without the signing key in the environment `publish`, a release stops before anything
  is pushed.
- **Build job.** It has no App token and no write permission, because it runs package code. Only the
  publish job mints the token.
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
- **Verified archive.** S20.2 points the dependency at the verified local file in every install. The
  consumers install in many jobs and image builds, so the action proves instead that `bun.lock` holds
  the sha512 of the signed tarball. bun compares it before it unpacks: tried with a changed tarball,
  1.4.4 and 1.4.5 always refuse it, 1.4.0 to 1.4.3 accept it from their cache, and 1.3 installs it.
  The action therefore demands 1.4.4, and `website` has to upgrade first. The action also hands over
  the verified file.
- **Before the install.** A download that differs from `bun.lock` fails before the install everywhere.
  A release whose own signature is bad fails only in the job that runs the action. Parallel jobs of
  that pull request may install it, so the job must be a required check in both consumers.
- **Network.** UT-FR-13 asks for a check without network access to ui-toolkit. The action comes from
  this repository and downloads the release. A consumer can copy the scripts, not avoid the download.
- **Negative case.** The consumers get no `make verify-ui-toolkit-signature` and no tampered fixture of
  their own. The rejections are tested here, in `release_signing.bats` and the rehearsal, and the test
  plan of the consumer pull requests has a manual one.
- **Renovate dry run.** UT-FR-18 asks for a full one. On 2026-12-23 Renovate 45.23.2 ran with
  `--dry-run=lookup` on local copies of `crm` and `website` against a mocked release list: `v0.9.0`
  gives one branch in each; a prerelease, or a consumer on the newest release, gives none. A full run
  needs a signed release and the App of the consumers.
- **Preset.** It reads `github-releases` and changes a URL, not a digest, so
  `github-release-attachments` is not needed. The Renovate validator runs in a path-filtered
  workflow, because its image has 1.9 GB.
