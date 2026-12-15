# Changelog

User-visible changes per release. The section for a version is its release
notes and its tag message (`scripts/changelog-section.sh`); the release PR
turns `## Unreleased` into `## X.Y.Z — YYYY-MM-DD`
([docs/releasing.md](docs/releasing.md)).

## Unreleased

- First version: the `greet` command, `--version` and `--help`.
- Release archives for Linux, macOS and Windows, each for x86_64 and
  aarch64, with a `.sha256` file beside each. The Linux builds are static
  (musl), so they run on any distribution; the Windows builds are `.zip`
  files.
- Each release carries a CycloneDX SBOM, and on public repositories build
  provenance and SBOM attestations that `gh attestation verify` checks.
- Release binaries embed their dependency list (`cargo auditable`), so
  `cargo audit bin` can check an installed binary against the RustSec
  advisory database.
