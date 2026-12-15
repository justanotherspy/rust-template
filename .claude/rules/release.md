---
paths:
  - "CHANGELOG.md"
  - ".github/workflows/release.yml"
  - ".github/homebrew/**"
  - "scripts/changelog-section.sh"
  - "scripts/render-cask.sh"
  - "scripts/release-check.sh"
  - "scripts/package-release.sh"
---

# Releases, the changelog and the Homebrew cask

A release is a signed, annotated `vX.Y.Z` tag on `main`.
`.github/workflows/release.yml` does the rest and stops once, before the
Homebrew cask is published, for the maintainer's approval.
`docs/releasing.md` is the runbook; the `release` skill (`/release X.Y.Z`)
walks it.

<!-- TEMPLATE:START -->
The template itself never releases: `release.yml`'s `verify` job skips
itself in `justanotherspy/rust-template`, and every other job needs it.
<!-- TEMPLATE:END -->

## The changelog

- A user-visible change adds a line under `## Unreleased` at the top of
  `CHANGELOG.md`, in the same pull request.
- The release PR renames that heading to `## X.Y.Z — YYYY-MM-DD`, with an
  em dash. `scripts/changelog-section.sh`, `scripts/release-check.sh` and
  the workflow's `verify` job parse exactly that shape: keep it, and do not
  switch to Keep a Changelog's `## [X.Y.Z]` brackets.
- A version's section is its tag message and its release notes, so it must
  not be empty. `### ` subheadings survive because the tag is created with
  `git tag -s --cleanup=verbatim` (git's default cleanup strips lines that
  start with `#`).

## Cutting one

1. **Release PR** on `release/X.Y.Z`: bump `version` in `Cargo.toml`, run
   `just check` (it updates `Cargo.lock`), rename `## Unreleased`, merge
   once CI is green.
2. On an up-to-date `main`: `just release-check X.Y.Z` (read-only; the same
   conditions `verify` enforces), then `just tag X.Y.Z`, which checks again,
   asks for confirmation and creates the signed tag. It does not push.
3. **The maintainer pushes the tag** (`git push origin vX.Y.Z`). Claude
   never pushes a release tag; Claude Code on the web refuses tag pushes
   anyway, and pushing tags asks for permission locally. While an unpushed
   release tag exists locally, Claude pushes branches with
   `git push --no-follow-tags`: with `push.followTags=true` in a git
   config, a plain `git push` would send the tag too, with nothing on the
   command line to show it.
4. The maintainer approves the `publish cask (approval)` job after reading
   the rendered cask (its version newer than the tap's), the release page
   and the attestations.

A release tag is never moved or deleted: anything that needs a code change
is a new version. Re-run failed jobs only for a settings or transient
failure, and never *Re-run all jobs* once `publish pre-release` has
succeeded (the release is published and frozen).

## The workflow's contract

- Jobs: `verify tag` -> `draft release` -> `build <target>` (six targets)
  and `sbom` -> `attest and attach assets` -> `publish pre-release` (seal)
  -> `render and check cask` -> `publish cask (approval)` (the `release`
  environment) -> `mark latest`. One release at a time, never cancelled.
- **Immutable releases**: every asset goes on the *draft*; `seal` publishes
  only when the draft holds exactly the expected set, each asset byte for
  byte the file this run built (the `release-*` artifacts and the
  `provenance` artifact). After publishing, only the title, notes and
  pre-release/latest flags can change.
- **Older versions still release, but never move back the tap or
  *Latest***: `publish` leaves a newer cask in the tap alone (with a
  warning), and `promote` passes `--latest` only when the tag is the
  highest full release, `--latest=false` otherwise.
- **Asset names** are a contract between `release.yml` (its `TARGETS`
  list), `scripts/package-release.sh`, `scripts/render-cask.sh`, the cask
  template and `docs/releasing.md`; change them together:
  - targets `x86_64-unknown-linux-musl`, `aarch64-unknown-linux-musl`,
    `x86_64-apple-darwin`, `aarch64-apple-darwin`,
    `x86_64-pc-windows-msvc`, `aarch64-pc-windows-msvc`;
  - `<name>-<target>.tar.gz` (unix) or `<name>-<target>.zip` (Windows),
    each with `<name>-<target>.sha256` in sha256sum's format
    (`<hex>  <archive>`);
  - one `<name>-<version>.cdx.json` (CycloneDX 1.6): 13 assets;
  - on public repositories, `<name>-<version>.provenance.sigstore.json`
    too: 14. Private repositories skip attestations (they need GitHub
    Enterprise Cloud) and the cask (a public tap cannot download private
    assets).
- **Builds** run `cargo auditable build --release --locked --target <t>`
  (cargo-auditable 0.7.8 or later), restore no cache, hold no write token,
  and never set `RUSTFLAGS` (the Windows static CRT and Control Flow Guard
  come from `.cargo/config.toml`). The Linux builds are static musl.
- **SBOM**: `cargo cyclonedx` always gets `--format json --spec-version
  1.6`; never set `SOURCE_DATE_EPOCH` in that step (cargo-cyclonedx then
  drops the serial number and `actions/attest` rejects the SBOM).
- The cask is pushed to `justanotherspy/homebrew-tap` as
  `Casks/<name>.rb` with a short-lived octo-sts token; no stored secret.

## Repository state it needs

Settings, not files (`scripts/repo-settings.sh` applies most of them): the
`release` environment with the maintainer as required reviewer, *Prevent
self-review* off, administrator bypass off, deployments limited to `v*`
tags (`verify` checks this on public repositories); the `v*` tag ruleset
(`.github/rulesets/tags.json`: only administrators create tags;
`tags-locked.json`, with no bypass: signatures required, no update or
deletion); immutable releases on; and in the tap,
`.github/chainguard/<repo>.sts.yaml` trusting the repository's
`environment:release` OIDC subject with `contents: write`.

## The cask template is declarative, not Ruby

`.github/homebrew/cask.rb.tmpl`:

- `postflight_steps` (not a `postflight` block) takes a fixed vocabulary:
  `run`, not `system_command`; `on_macos`, not `if OS.mac?`.
- Ruby interpolation does not run inside it, so the staged binary is
  `"{{staged_path}}/<name>"`, a Homebrew install-step token.
- `url ... verified:` is deprecated: use a bare `url`.
- Homebrew 7 raises on deprecated stanzas under `HOMEBREW_DEVELOPER`, so
  these are load-bearing.
- Homebrew 7 loads a third-party tap's cask only once it is trusted. The
  render job runs `brew trust --cask` for the one cask before `brew
  fetch`; never set `HOMEBREW_NO_REQUIRE_TAP_TRUST`, which turns the check
  off everywhere.
- `brew fetch` only downloads and checksums. Check the quarantine strip by
  hand at the first release's approval gate, from a throwaway local tap
  (Homebrew no longer installs a cask from a bare file): on a Mac,
  `gh run download <run-id> --name cask`,
  `mkdir -p "$(brew --repository local/check)/Casks"`, copy `<name>.rb`
  there, `brew install --cask local/check/<name>`, then
  `xattr -p com.apple.quarantine "$(brew --prefix)/bin/<name>"` must say
  *No such xattr* (`must_succeed: false` would also swallow a wrong path).
  Clean up with `brew uninstall --cask local/check/<name>`,
  `brew untrust --cask local/check/<name>` and `brew untap local/check`.
  Not `brew tap-new`: it is a developer command and turns Homebrew's
  developer mode on.
