---
name: release
description: Cut a release of this project, version X.Y.Z, from the release pull request through the signed tag, the approval gate and checking the published release. Only when the maintainer asks for a release.
argument-hint: "X.Y.Z"
disable-model-invocation: true
---

# Release $ARGUMENTS

The version to release is `$ARGUMENTS` (written X.Y.Z below). If it is
empty or not of the form `X.Y.Z` (digits, no leading `v`), ask for it and
stop. `docs/releasing.md` is the full runbook and
`.claude/rules/release.md` the rules; this is the order of work.

A release is a signed, annotated `vX.Y.Z` tag on `main`. Pushing it starts
`.github/workflows/release.yml`, which stops once, before the Homebrew cask
is published, for the maintainer's approval. A release tag is never moved or
deleted, so every check below happens before the tag exists.

## 0. Before starting

- Read `version` in `Cargo.toml` and the `## Unreleased` section of
  `CHANGELOG.md`. If `## Unreleased` is missing or empty there is nothing
  to release: say so and stop. Check that X.Y.Z is the right bump for what
  it lists (a breaking change is a new major, or a new minor while the
  major is 0); if it is not, say so and wait for an answer.
- `main` must be green: check its latest CI run before going on.

## 1. The release pull request

1. From an up-to-date `main`, create the branch `release/X.Y.Z`.
2. In `Cargo.toml`, set `version = "X.Y.Z"`.
3. Run `just check`. It updates the package's entry in `Cargo.lock` and must
   pass. Both files go in the commit.
4. In `CHANGELOG.md`, rename `## Unreleased` to `## X.Y.Z — YYYY-MM-DD`
   (today's date, and an em dash: the scripts parse exactly that heading).
   Keep the entries; fix wording or grouping if needed, never invent one.
   The section becomes the tag message and the release notes.
5. Commit (signed, Conventional Commits): `chore(release): vX.Y.Z`. Push
   and open the pull request as a draft, then mark it ready once CI is
   green. CI failures arrive through the shuck monitor: do not poll CI in a
   shell.
6. The maintainer merges it. If the merge lands on a later day, update the
   date in the heading first (another commit on the same pull request).

## 2. Check and tag (on the maintainer's machine)

Tagging needs the maintainer's signing key and pushing a tag is refused in
Claude Code on the web, so this part happens in a local session or in the
maintainer's own terminal.

1. `git switch main && git pull --ff-only`
2. `just release-check X.Y.Z`. It is read-only and stops at the first
   problem: the version shape, `Cargo.toml` and `Cargo.lock` agree, the
   dated changelog section with a body and no `## Unreleased`, on `main`
   with a clean tree at exactly `origin/main`, and no `vX.Y.Z` tag here or
   on `origin`. Fix a failure with another pull request, never on `main`.
3. `just tag X.Y.Z` runs the same checks, asks for confirmation and creates
   the signed annotated tag from the changelog section. It cannot answer
   its own confirmation prompt from Claude's shell, and signing may ask for
   a passphrase, so hand the maintainer the command. If asked to run it
   anyway, use `just --yes tag X.Y.Z`; the permission prompt that follows
   is the confirmation.
4. Check the tag: `git verify-tag vX.Y.Z` (a good signature) and
   `git cat-file -p vX.Y.Z` (the message is the changelog section).
5. **The maintainer pushes it**: `git push origin vX.Y.Z`. Never push a
   release tag yourself. Until the maintainer has pushed it, push any
   branch with `git push --no-follow-tags`: with `push.followTags=true` in
   a git config, a plain `git push` also sends every annotated tag in the
   pushed history, this one included, with nothing on the command line to
   show it.

## 3. While the workflow runs

A tag is not a pull request, so the shuck monitor does not follow this run.
When the maintainer asks how it is going, look once rather than looping:
`gh run list --workflow release.yml --limit 3`, then
`gh run view <run-id>` (`--log-failed` for a failed job's logs).

The jobs: `verify tag`, `draft release`, six `build <target>` jobs and
`sbom`, `attest and attach assets`, `publish pre-release`, `render and check
cask`, `publish cask (approval)`, `mark latest`.

If a job fails:

- **A settings or transient failure** (an environment rule, a runner
  hiccup, an octo-sts 403 fixed in the tap): fix the cause, then re-run the
  failed jobs only (`gh run rerun <run-id> --failed`).
- **Never re-run all jobs once `publish pre-release` has succeeded**: the
  release is published and frozen, and `draft release` refuses it.
- **Anything that needs a code change is a new version.** If the failure
  came before `publish pre-release`, the maintainer deletes the leftover
  draft (`gh release delete vX.Y.Z` keeps the tag), the fix goes to `main`
  through a pull request, and the next release is X.Y.Z+1.

## 4. At the approval gate

`publish cask (approval)` waits in the `release` environment. Before the
maintainer approves (run page, *Review deployments*, `release`), help them
check:

- The `render and check cask` log: the cask's `version` is X.Y.Z; its four
  URLs point at this repository's `vX.Y.Z` release, at the `apple-darwin`
  and `unknown-linux-musl` archives; each `sha256` matches that archive's
  `.sha256` asset; the `brew fetch` step passed. The audit and style output
  is advisory.
- The release page: the notes are the changelog section and the asset list
  is complete: 14 on a public repository (six archives, six `.sha256`, the
  `.cdx.json` SBOM and the `.provenance.sigstore.json` bundle), 13 on a
  private one, which also gets no cask.
- The attestations (repository, *Actions*, *Attestations*): one provenance
  and one SBOM attestation from this run.
- The version: X.Y.Z is newer than the tap's current
  `Casks/rust-template.rb` (otherwise the publish job pushes nothing) and
  than every full release, not counting pre-releases (otherwise `mark
  latest` passes `--latest=false`), each with a warning. A rejected
  pre-release holds back neither. An older version still publishes.
- **First release of a repository only**: on a Mac, from a throwaway local
  tap (Homebrew no longer installs a cask from a bare file; not `brew
  tap-new`, which turns developer mode on):

  ```sh
  gh run download <run-id> --repo justanotherspy/rust-template --name cask
  mkdir -p "$(brew --repository local/check)/Casks"
  cp rust-template.rb "$(brew --repository local/check)/Casks/"
  brew install --cask local/check/rust-template
  xattr -p com.apple.quarantine "$(brew --prefix)/bin/rust-template"
  ```

  The last command must say `No such xattr`. `brew install` asks before it
  trusts the local cask, so the maintainer runs these in their own
  terminal. Then clean up:

  ```sh
  brew uninstall --cask local/check/rust-template
  brew untrust --cask local/check/rust-template
  brew untap local/check
  ```

Approving is the maintainer's click; never approve a deployment for them.
Rejecting leaves a published pre-release with every asset and no cask.

## 5. Check the published release

Once `mark latest` has finished:

1. `gh release view vX.Y.Z --repo justanotherspy/rust-template`: not a
   draft or pre-release, the notes and the full asset list.
2. Download one archive with its checksum and check both:

   ```sh
   gh release download vX.Y.Z --repo justanotherspy/rust-template \
     --pattern 'rust-template-x86_64-unknown-linux-musl.*'
   sha256sum -c rust-template-x86_64-unknown-linux-musl.sha256   # macOS: shasum -a 256 -c
   gh attestation verify rust-template-x86_64-unknown-linux-musl.tar.gz \
     --repo justanotherspy/rust-template \
     --signer-workflow justanotherspy/rust-template/.github/workflows/release.yml
   gh release verify vX.Y.Z --repo justanotherspy/rust-template
   gh release verify-asset vX.Y.Z rust-template-x86_64-unknown-linux-musl.tar.gz \
     --repo justanotherspy/rust-template
   ```

   (The attestation and release verifications apply to public repositories
   with immutable releases on.)
3. The tap: `brew update && brew install --cask justanotherspy/tap/rust-template`
   (or `brew upgrade --cask rust-template`), then `rust-template --version`
   prints X.Y.Z. If the publish job left a newer cask in the tap, it prints
   that version instead, and this check does not apply.
4. Report what was checked, and open `## Unreleased` again at the top of
   `CHANGELOG.md` in the next pull request that has a user-visible change.

Do the downloads in a scratch directory, not in the repository.
