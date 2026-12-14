# Releasing

The maintainer's runbook. A release is a signed, annotated `vX.Y.Z` tag on
`main`; `.github/workflows/release.yml` does the rest and stops once, before
the Homebrew cask is published, for your approval.

<!-- TEMPLATE:START -->
The template itself never releases: the workflow's `verify` job skips itself
in `justanotherspy/rust-template`, and every other job depends on it. A
repository generated from the template releases without editing the
workflow, since it reads the binary name from `Cargo.toml` and the tap
identity from the repository name. It does need the one-time repository
state below.
<!-- TEMPLATE:END -->

## What a release publishes

Six targets, each built natively on its own runner except x86_64 macOS
(cross-built on Apple silicon):

| target | runner | archive |
|---|---|---|
| `x86_64-unknown-linux-musl` | `ubuntu-24.04` | `rust-template-x86_64-unknown-linux-musl.tar.gz` |
| `aarch64-unknown-linux-musl` | `ubuntu-24.04-arm` | `rust-template-aarch64-unknown-linux-musl.tar.gz` |
| `x86_64-apple-darwin` | `macos-latest` | `rust-template-x86_64-apple-darwin.tar.gz` |
| `aarch64-apple-darwin` | `macos-latest` | `rust-template-aarch64-apple-darwin.tar.gz` |
| `x86_64-pc-windows-msvc` | `windows-latest` | `rust-template-x86_64-pc-windows-msvc.zip` |
| `aarch64-pc-windows-msvc` | `windows-11-arm` | `rust-template-aarch64-pc-windows-msvc.zip` |

The Linux builds are static (musl), so they run on any distribution
whatever its glibc; the Windows builds link the C runtime statically
(`.cargo/config.toml`). Each archive holds the binary, `LICENSE` and
`README.md`, and has a `rust-template-<target>.sha256` beside it in
sha256sum's format. Every binary is built with `cargo auditable`, which
embeds its exact dependency list.

On top of the 12 archive and checksum files:

- `rust-template-X.Y.Z.cdx.json`: a CycloneDX 1.6 SBOM covering every target
  (dev-dependencies left out). 13 assets.
- `rust-template-X.Y.Z.provenance.sigstore.json`: the build provenance
  attestation's Sigstore bundle, on public repositories only. 14 assets.

On public repositories the workflow also stores two attestations in the
repository's attestations API: SLSA build provenance for the archives and
the SBOM, and an SBOM attestation binding the SBOM to the archives. Private
repositories skip both (attestations there need GitHub Enterprise Cloud) and
skip the cask (a public tap cannot download private assets).

## Cutting a release

1. **Release PR** on a `release/X.Y.Z` branch:
   - bump `version` in `Cargo.toml`, and let `just check` update
     `Cargo.lock`;
   - rename `## Unreleased` in `CHANGELOG.md` to `## X.Y.Z — YYYY-MM-DD`
     (an em dash; `scripts/changelog-section.sh` parses that heading, and the
     section becomes the tag message and the release notes);
   - merge it once CI is green.
2. **Check**, on an up-to-date `main`:

   ```sh
   git switch main && git pull
   just release-check X.Y.Z
   ```

   `scripts/release-check.sh` is read-only and stops at the first problem:
   the version is `X.Y.Z`, `Cargo.toml` and `Cargo.lock` agree with it,
   `CHANGELOG.md` has the dated section with a body and no `## Unreleased`,
   you are on `main` with a clean tree at exactly `origin/main` (it fetches
   first), and `vX.Y.Z` exists neither locally nor on `origin`.
3. **Tag**: `just tag X.Y.Z` runs the same checks, asks for confirmation,
   and creates the signed annotated tag whose message is the changelog
   section (`git tag -s --cleanup=verbatim`, so `### ` subheadings survive).
   It does not push.
4. **Push** the tag, which starts the workflow:

   ```sh
   git push origin vX.Y.Z
   ```

5. **Approve** the `publish cask (approval)` job once you have read what the
   approval gate asks you to read (below): the run page, *Review
   deployments*, `release`.

## What each job does

| job | permissions | what it does |
|---|---|---|
| `verify tag` | `contents: read`, `actions: read` | The tag is `vX.Y.Z`, names `Cargo.toml`'s version, agrees with `Cargo.lock`, is an ancestor of `main`, and is annotated (a verified signature is reported, not required); `CHANGELOG.md` has a non-empty section and no `## Unreleased`. On public repositories the `release` environment must exist with a required reviewer, administrator bypass off, and a deployment policy of exactly the tag rule `v*`. |
| `draft release` | `contents: write` | Creates a draft pre-release with the changelog section as notes, or keeps the draft an earlier attempt made. Fails if a published release for the tag already exists. |
| `build <target>` | `contents: read` | Installs the toolchain from `rust-toolchain.toml` and the target, installs cargo-auditable 0.7.8 (prebuilt, checksummed by `taiki-e/install-action`), runs `cargo auditable build --release --locked --target <target>`, checks that the binary reports `X.Y.Z` (except the cross-built x86_64 macOS one), and packages it with `scripts/package-release.sh`. It runs every dependency's build script, so it holds no write token and no cache. |
| `sbom` | `contents: read` | `cargo cyclonedx --format json --spec-version 1.6 --target all`, checked to be a CycloneDX 1.6 document with a serial number, and checked not to have changed `Cargo.lock`. |
| `attest and attach assets` | `contents: write`, `id-token: write`, `attestations: write` | Downloads the artifacts, requires exactly the 13 expected files, re-verifies every `.sha256`, creates the attestations and saves the provenance bundle (public repositories), and uploads everything to the draft. |
| `publish pre-release` | `contents: write` | Requires the draft to hold exactly the expected uploaded assets (13, or 14 on public repositories), each byte for byte the file this run built (it downloads the run's artifacts and the draft's assets and compares them), then publishes it as a pre-release. With immutable releases on, this freezes its assets and its tag. |
| `render and check cask` | `contents: read` | Public repositories only. `scripts/render-cask.sh` downloads the two macOS archives and the two musl Linux archives with their `.sha256` files, checks them, and fills `.github/homebrew/cask.rb.tmpl`. The cask is printed in the log, trusted on its own (`brew trust --cask`, which Homebrew 7 needs before it loads a third-party tap's cask), `brew fetch`ed (blocking), audited (advisory), and kept as the `cask` artifact. |
| `publish cask (approval)` | `id-token: write` | Waits in the `release` environment for your approval, exchanges its OIDC token with octo-sts for a token scoped to `justanotherspy/homebrew-tap`, and pushes exactly the rendered cask as `Casks/rust-template.rb`. When the tap's cask is already a newer version, it pushes nothing and leaves a warning. |
| `mark latest` | `contents: write` | Clears the pre-release flag and marks the release *Latest*, only once the cask is published (or straight after `publish pre-release` on a private repository), and only when it is the highest full (not pre-release) release; an older one is published with `--latest=false` and a warning. |

Every action is pinned to a commit SHA, every checkout that does not push
drops its token, and no job restores a cache. One release runs at a time;
a second tag waits behind one that is waiting for approval.

## At the approval gate

Before you approve, read:

- the `render and check cask` log: the cask as it will be pushed. The
  version is `X.Y.Z`; the four URLs point at this repository's `vX.Y.Z`
  release, at the `apple-darwin` and `unknown-linux-musl` archives; each
  `sha256` matches that archive's `.sha256` asset on the release page; the
  `brew fetch` step passed. The audit and style output is advisory.
- the release page: the notes are the changelog section, and the asset list
  is complete (14 on a public repository).
- the attestations (repository, *Actions*, *Attestations*): one provenance
  and one SBOM attestation for this run.
- the version: `X.Y.Z` is newer than the tap's current
  `Casks/rust-template.rb` (otherwise `publish cask (approval)` pushes
  nothing) and than every full release, not counting pre-releases
  (otherwise `mark latest` passes `--latest=false`), each with a warning.
  A rejected pre-release holds back neither. An older version (a late tag
  on an earlier commit) still publishes.

On the first release of a repository, also check the quarantine strip by
hand, since `brew fetch` downloads and checksums but never installs.
Homebrew no longer installs a cask from a bare file, so on a Mac put the
run's `cask` artifact in a throwaway local tap and install it from there.
The tap is a plain directory in Homebrew's `Taps` folder: `brew tap-new`
would make one too, but it is a developer command and turns Homebrew's
developer mode on. The run id is the number in the run page's URL.

```sh
gh run download <run-id> --repo justanotherspy/rust-template --name cask
mkdir -p "$(brew --repository local/check)/Casks"
cp rust-template.rb "$(brew --repository local/check)/Casks/"
brew install --cask local/check/rust-template
xattr -p com.apple.quarantine "$(brew --prefix)/bin/rust-template"
```

`brew install` asks before it trusts the local cask, and the last command
must answer `No such xattr`. The cask's `postflight_steps` strip the flag
with `must_succeed: false`, which would also swallow a wrong path. Then
clean up:

```sh
brew uninstall --cask local/check/rust-template
brew untrust --cask local/check/rust-template
brew untap local/check
```

Rejecting the approval leaves a published pre-release with every asset and
no cask; re-run the publish job later to approve it after all.

## When a job fails

- **A settings or transient failure** (a missing environment rule, a runner
  hiccup, an octo-sts 403 fixed in the tap): fix the cause, then *Re-run
  failed jobs*. Jobs before `publish pre-release` pick up the existing
  draft; jobs after it re-render from the published assets.
- **Never *Re-run all jobs* after `publish pre-release` has succeeded**:
  the release is published and frozen, so `draft release` refuses it.
- **Anything that needs a code change is a new version.** A release tag is
  never moved or deleted (the tag ruleset forbids it, and a deleted
  immutable release's tag can never be used again). If the failure came
  before `publish pre-release`, delete the leftover draft
  (`gh release delete vX.Y.Z`, which keeps the tag), fix the code on `main`,
  and release `X.Y.Z+1`.

## One-time repository state

A template copies files, not settings. Before the first tag:

- **The `release` environment** (*Settings*, *Environments*): yourself as
  required reviewer, *Prevent self-review* off (a sole maintainer approves
  their own releases), *Allow administrators to bypass configured protection
  rules* off, and *Deployment branches and tags* set to *Selected* with the
  one tag rule `v*`. `scripts/repo-settings.sh` creates it this way, and
  `verify tag` checks the reviewer, the bypass setting and the tag rule on
  every release of a public repository.
  On GitHub Free, Pro and Team, required reviewers work only in public
  repositories.
- **The `v*` tag rulesets** (applied by `scripts/repo-settings.sh`):
  `.github/rulesets/tags.json` lets only administrators create release
  tags, and `.github/rulesets/tags-locked.json`, which has no bypass at
  all, requires signatures and forbids updating or deleting a tag. They
  are two rulesets because a bypass covers every rule in its ruleset: one
  ruleset with an admin bypass would let an admin push an unsigned tag.
- **Immutable releases** (*Settings*, *General*, *Releases*, or
  `gh api --method PUT repos/justanotherspy/rust-template/immutable-releases`):
  the workflow is built for them (draft, attach everything, then publish),
  and publishing an immutable release adds GitHub's own release attestation.
- **The tap's trust policy**: add
  `.github/chainguard/rust-template.sts.yaml` to
  [`justanotherspy/homebrew-tap`](https://github.com/justanotherspy/homebrew-tap),
  and list the cask in the tap's README:

  ```yaml
  issuer: https://token.actions.githubusercontent.com
  subject: repo:justanotherspy@<owner id>/rust-template@<repository id>:environment:release
  permissions:
    contents: write
  ```

  Newer repositories issue GitHub's immutable OIDC subject, which carries
  the owner's and the repository's numeric IDs, so a renamed or re-created
  repository can never match. Print the exact subject with

  ```sh
  gh api repos/justanotherspy/rust-template \
    --jq '"repo:\(.owner.login)@\(.owner.id)/\(.name)@\(.id):environment:release"'
  ```

  An older repository issues the name-only form
  (`repo:justanotherspy/rust-template:environment:release`); octo-sts
  answers 403 when the policy names the other one. octo-sts caches trust
  policies for about five minutes: after changing the file, wait that long
  before re-running the job. The octo-sts app is already installed on the
  tap and is a bypass actor on its `main` ruleset, which every publisher
  relies on to push without a pull request.

## Verifying a download

Each command below is for a user who downloaded an asset from the release
page; replace the file names with the ones downloaded.

The checksum (Linux, Git Bash; then macOS; then PowerShell):

```sh
sha256sum -c rust-template-x86_64-unknown-linux-musl.sha256
shasum -a 256 -c rust-template-aarch64-apple-darwin.sha256
```

```powershell
$want = (Get-Content rust-template-x86_64-pc-windows-msvc.sha256).Split(' ')[0]
(Get-FileHash rust-template-x86_64-pc-windows-msvc.zip -Algorithm SHA256).Hash -eq $want
```

Build provenance (public repositories), which proves the archive was built
by this repository's release workflow from the tagged commit:

```sh
gh attestation verify rust-template-x86_64-unknown-linux-musl.tar.gz \
  --repo justanotherspy/rust-template \
  --signer-workflow justanotherspy/rust-template/.github/workflows/release.yml
```

The SBOM attestation, which binds the published SBOM to the archive:

```sh
gh attestation verify rust-template-x86_64-unknown-linux-musl.tar.gz \
  --repo justanotherspy/rust-template --predicate-type https://cyclonedx.org/bom
```

The same, against the bundle attached to the release rather than the
attestations API:

```sh
gh attestation verify rust-template-x86_64-unknown-linux-musl.tar.gz \
  --repo justanotherspy/rust-template \
  --bundle rust-template-X.Y.Z.provenance.sigstore.json
```

GitHub's release attestation (immutable releases), which proves the asset
is the one the release was published with:

```sh
gh release verify vX.Y.Z --repo justanotherspy/rust-template
gh release verify-asset vX.Y.Z rust-template-x86_64-unknown-linux-musl.tar.gz \
  --repo justanotherspy/rust-template
```

The dependency list embedded in the binary, checked against the RustSec
advisory database (`cargo install cargo-audit --locked` first):

```sh
cargo audit bin rust-template
```
