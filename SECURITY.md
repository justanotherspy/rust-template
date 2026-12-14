# Security policy

## Supported versions

Only the latest release receives security fixes. Please check that a problem
is still present in the latest release before reporting it.

<!-- TEMPLATE:START -->
The template repository itself publishes no releases. Report a problem in
the template's files (workflows, scripts, settings) the same way.
<!-- TEMPLATE:END -->

## Reporting a vulnerability

**Please do not report a vulnerability in a public issue, pull request or
discussion.**

Report it privately through GitHub's private vulnerability reporting:
[open a report][advisories] (the **Security** tab, then **Report a
vulnerability**). Only the repository's maintainers can see it. Please
include:

- what the problem is and what an attacker could do with it;
- the steps to reproduce it, or a proof of concept;
- the affected versions and platforms (operating system and release
  target), and how you installed the program (release archive, Homebrew
  cask, or built from source);
- a suggested fix, if you have one.

If the link does not offer the form, open a public issue that asks the
maintainer listed in [CODEOWNERS](.github/CODEOWNERS) to turn private
reporting on, with no details of the problem.

A vulnerability in one of the project's dependencies belongs with that
project; tell us as well if a release here ships an affected version.

[advisories]: https://github.com/justanotherspy/rust-template/security/advisories/new

## What to expect

This project has one maintainer, so these are aims, not guarantees. The
maintainer aims to:

- acknowledge the report within a week;
- confirm the problem or explain why it is not one, and keep you informed
  while a fix is worked on in the private advisory;
- release the fix as a new version and publish a GitHub security advisory
  (with a CVE, requested through GitHub, where one applies);
- credit you in the advisory, unless you would rather not be named.

Please keep the report private until the advisory is published.

## Hardening in place

`docs/security.md` is the threat model: what each control defends against
and which file implements it.

**The binary**

- `unsafe` code is forbidden (`unsafe_code = "forbid"` in `Cargo.toml`), and
  clippy denies every panic path outside tests.
- Release builds keep integer overflow checks on and abort on panic
  (`overflow-checks = true`, `panic = "abort"`).
- Windows builds link the C runtime statically and turn on Control Flow
  Guard (`.cargo/config.toml`). Linux builds are static musl binaries.

**Releases**

- A release is built from a signed, annotated tag on `main`. Only
  administrators can create a `v*` tag, and nobody can move or delete one
  or push one unsigned (two tag rulesets, one of them with no bypass).
- The build jobs hold no write token and restore no cache.
- Every binary is built with `cargo auditable`, which embeds its exact
  dependency list, so `cargo audit bin` can check it later.
- Each release carries a CycloneDX SBOM, and on public repositories SLSA
  build provenance and an SBOM attestation, signed through Sigstore.
- Releases are immutable: every asset is attached to a draft, and the draft
  is published only when it holds exactly the expected set. After that its
  assets and tag are frozen.
- Each archive has a SHA-256 checksum file. The checksums are re-verified
  before upload, and again by `scripts/render-cask.sh` against the published
  `.sha256` files before the Homebrew cask is written.
- The cask is pushed only after the maintainer approves the release
  environment, with a short-lived token scoped to the tap (octo-sts). No
  long-lived token is stored.

**Supply chain**

- `cargo-deny` enforces the policy in `deny.toml` on every pull request:
  RustSec advisories (including unmaintained and unsound crates and yanked
  versions), an allow-list of licences, no wildcard versions, and crates.io
  as the only source. The advisories are checked again every day.
  Dependency review checks each pull request against GitHub's advisory
  database and the same licences.
- Renovate keeps dependencies, actions and the setup scripts' crates.io
  tool pins current; the hash-pinned downloads are bumped by hand. A new
  action release waits seven days before Renovate proposes it, and an
  update that moves a pinned action tag to other code waits for the
  maintainer instead of merging itself. TruffleHog is the exception: its
  action and scanner image are proposed together as soon as a release is
  out, in a pull request that never merges itself, and its
  `renovate/stability-days` check turns green once the action release is
  seven days old. Merge it only then.
- Every GitHub Action is pinned to a full commit SHA, and the repository
  requires it. zizmor and actionlint audit the workflows. Every workflow
  starts with no token permissions and grants each job only what it needs.
- CI installs its tools from checksummed manifests or pinned SHA-256s, and
  the setup scripts check every download against a pinned SHA-256.

**The repository**

- CodeQL analyses the Rust code and the workflows, and the `main` ruleset
  blocks a merge on an error or a high-or-higher security alert. On public
  repositories, OpenSSF Scorecard reports on the repository's practices.
- TruffleHog, its scanner image pinned by digest, scans every push to
  `main` and every pull request for credentials, and GitHub secret scanning
  runs with push protection.
- Signed commits, pull requests and the required CI checks are enforced by
  the `main` ruleset, which nobody can bypass.

## Verifying a release

`docs/releasing.md` ("Verifying a download") has the full commands. In
short, after downloading an archive and its `.sha256` file:

```sh
sha256sum -c rust-template-x86_64-unknown-linux-musl.sha256    # macOS: shasum -a 256 -c
gh attestation verify rust-template-x86_64-unknown-linux-musl.tar.gz \
  --repo justanotherspy/rust-template
cargo audit bin rust-template    # after extracting; needs cargo-audit
```
