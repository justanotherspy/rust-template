---
paths:
  - ".github/**"
---

# GitHub workflows and repository settings

<!-- TEMPLATE:START -->
## The template naming rule

`.github/workflows/template-cleanup.yml` renames a generated repository by
rewriting `justanotherspy/rust-template`, `rust-template`, `rust_template`
and `RUST_TEMPLATE` in every text file **outside `.github/workflows/`** (an
Actions token may not push workflow changes). So nothing under
`.github/workflows/` may name the project: workflows read the binary and
cask name from `Cargo.toml` and the tap identity from
`github.event.repository.name`. The only exceptions are the two guards that
compare against the template itself (`release.yml`'s `verify` job and the
cleanup job), which must keep naming it. Everything else under `.github/`
(issue forms, CODEOWNERS, rulesets, the cask template) is rewritten, so
spell the name one of those four ways there.
<!-- TEMPLATE:END -->

## Invariants every workflow keeps

- **Every action is pinned to a full commit SHA** with a `# vX.Y.Z` comment
  (`uses: owner/action@<40 hex> # v1.2.3`); never a floating tag or branch.
  Renovate bumps the SHA and the comment together. Container images are
  pinned by digest.
- Tools come from `taiki-e/install-action` (its manifests carry a sha256
  for every download) with `fallback: none`, so it never installs what it
  has no checksum for. CI tools carry no version number, so the action's pin
  decides them; the release pins its two build tools
  (`cargo-auditable@0.7.8`, `cargo-cyclonedx@0.5.10`), which Renovate's
  github-actions manager reads from the `tool:` input and bumps as crates. Any other download is pinned and
  sha256-checked.
- `permissions: {}` at the workflow level; each job grants only what it
  needs, with a comment saying why for each permission. `id-token: write`
  and `contents: write` only in the jobs that use them.
- `persist-credentials: false` on every checkout that does not push.
- `timeout-minutes` on every job.
- `concurrency` with `cancel-in-progress: true` for workflows that run on
  pull requests, keyed so pushes to `main` and scheduled runs are never
  cancelled; never cancel a release in progress.
- No `${{ }}` expansion inside `run:`: pass values through `env:` and quote
  them in the script. Untrusted fields (titles, branch names, bodies) never
  reach a shell any other way.
- No `pull_request_target` and no `workflow_run` triggers.
- No caches in `release.yml`, and no write token in a job that runs
  third-party build scripts (any `cargo build`). Workflows that use no
  cache set `cache-mode: none` (`.github/actionlint.yaml` explains the
  ignore that key needs).
- Never set `RUSTFLAGS` in a workflow: it replaces `.cargo/config.toml`'s
  rustflags, and the Windows builds would silently lose the static CRT and
  Control Flow Guard.
- No `ubuntu-22.04` (deprecated). Arm64 runners (`ubuntu-24.04-arm`,
  `windows-11-arm`) are free and fine to use.
- `just actionlint` and `just zizmor` (`zizmor --offline .`) report
  nothing, and both run in `just ci`. Prefer clean under
  `zizmor --persona pedantic` too; an intentional finding gets an inline
  `# zizmor: ignore[<audit>]` with the reason next to it.

## Required checks: ci.yml and the main ruleset

The `name:`s of four jobs in `.github/workflows/ci.yml` are the required
status checks in `.github/rulesets/main.json` (contexts with
`integration_id: 15368`, GitHub Actions):

| job `name:` | runs |
|---|---|
| `linux (nightly)` | `just ci` with every tool installed (`CI` set, so `just lint-powershell` never skips) |
| `macos (nightly)` | `just check` |
| `windows (nightly)` | `just check` and `just lint-powershell` |
| `stable` | `cargo +stable test --workspace --locked` (proves no nightly-only code) |

Rename or add one in both files in the same change, then re-apply the
ruleset with `scripts/repo-settings.sh`; otherwise every pull request waits
for a check that never reports. `scripts/check-rulesets.sh` (the Linux job's
"Ruleset contexts match the job names" step) fails when they drift apart.
It also reports a required check that names a matrix job or a
reusable-workflow call, since those never report under their written name.
CodeQL gates through the ruleset rather than a status check: `main.json`'s
`code_scanning` rule blocks a pull request until CodeQL has results for it,
and while it adds an error alert or a high-or-higher security alert
(`codeql.yml` therefore has no path filter). On a private repository the
rule is applied only with the `CODE_SECURITY` variable set. Nothing else
gates: `coverage`, `bootstrap.yml`, Scorecard, zizmor, dependency review
and secret scanning report as checks that are not required.

## Other repository settings as code

- `.github/rulesets/*.json` (`main.json`, `tags.json`, `tags-locked.json`)
  are applied by `scripts/repo-settings.sh` (idempotent, `--dry-run`), once
  per generated repository, matched by their `name`. `main.json` has no
  bypass actors (Scorecard reads any bypass as admins exempt); `tags.json`
  lets only administrators create `v*` tags; `tags-locked.json` has no
  bypass and holds the rules nobody may skip (signatures, no update, no
  deletion). A bypass covers every rule in its ruleset, so never move a rule
  into a ruleset that has one.
- CodeQL runs as advanced setup (`codeql.yml`), which cannot coexist with
  the default setup, so `repo-settings.sh` switches the default off. CodeQL
  for Rust does not support nightly features: that job sets
  `RUSTUP_TOOLCHAIN: stable`. Rust extraction runs the dependencies' build
  scripts and proc macros, so the `analyze` job has no `security-events`
  permission and keeps its SARIF as an artifact; the `upload` job
  (checkout, download, `upload-sarif`) holds `security-events: write` and
  runs nothing from the repository.
- `.github/labels.yml` is the label list `labeler.yml` syncs; issue forms
  and Renovate must only use labels it lists.
- Release-specific rules (`release.yml`, the cask template) are in
  `.claude/rules/release.md`.
