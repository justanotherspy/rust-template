# CLAUDE.md: working rules for rust-template

rust-template is a Rust command-line tool. This file is the durable memory of
*how to work on this codebase*: read it before changing anything. `README.md`
is what a user needs; `CHANGELOG.md` is what changed for them. Rules for one
kind of file live in `.claude/rules/` and load when Claude works on it.

<!-- TEMPLATE:START -->
## This repository is the template

`justanotherspy/rust-template` is a GitHub template repository. A repository
generated from it is renamed by `.github/workflows/template-cleanup.yml`,
which rewrites `justanotherspy/rust-template`, `rust-template`,
`rust_template` and `RUST_TEMPLATE` in every text file **outside
`.github/workflows/`** (an Actions token may not push workflow changes),
hidden directories such as `.claude/`, `.cargo/` and `.devcontainer/`
included, points `CODEOWNERS` at the new owner, and deletes every block
between the `TEMPLATE:START` and `TEMPLATE:END` markers. So, when editing the
template:

- **Nothing under `.github/workflows/` may name the project.** Workflows read
  the binary and cask name from `Cargo.toml` and the tap identity from
  `github.event.repository.name`. The only exceptions are the two guards that
  compare against the template itself: `release.yml`'s `verify` job (which
  skips itself here) and the cleanup job (its `if` and `TEMPLATE_FULL`).
- **Every name a generated repository needs changed is spelled one of those
  four ways**, so the rewrite reaches it: `Cargo.toml`, the code and tests
  (`rust_template::`, the env prefix `RUST_TEMPLATE_NAME`,
  `env!("CARGO_BIN_EXE_rust-template")`), `bacon.toml` and the justfile's
  `bench` recipe, the dev container's `name`, the issue forms, and every doc
  that names the project or its URLs.
- **No file path may carry the name**: the cleanup has no `git mv` step (the
  cask template is `cask.rb.tmpl` for that reason).
- **Template-only prose goes between the markers**, one block per spot, the
  markers on lines of their own, written as HTML comments. Never write a
  marker's full comment text anywhere else: the cleanup deletes from any line
  that contains the start marker to the next line that contains the end one.
- **Settings are not copied.** A generated repository gets its rulesets
  (`.github/rulesets/*.json`), release environment and security settings from
  `scripts/repo-settings.sh`, run once by an admin; the cleanup pull request's
  checklist points at it, at `docs/releasing.md` ("One-time repository
  state") and at `docs/dev-station.md` (Dev Drive, WSL), so keep those
  sections.
- The template never releases: `release.yml`'s `verify` job skips itself
  here, and every other release job needs it.
<!-- TEMPLATE:END -->

## Documents (which file owns what)

| file | owns |
|---|---|
| `CLAUDE.md` | how to work here: protocol, toolchain, commands, security invariants |
| `.claude/rules/*.md` | rules for one kind of file, loaded with it (list below) |
| `README.md` | install, usage and development, for a human |
| `CHANGELOG.md` | user-visible changes per release; a release's section is its tag message and release notes |
| `CONTRIBUTING.md`, `CODE_OF_CONDUCT.md`, `SUPPORT.md` | contributor workflow, conduct, where to ask for help |
| `SECURITY.md` | supported versions, private vulnerability reporting, the hardening in place |
| `docs/security.md` | the threat model: what is protected, from what, by which file, and what was not done |
| `docs/rust-practices.md` | why each tool, lint, crate and pattern is here, citing the namtao.com write-ups it follows |
| `docs/dev-station.md` | setting up macOS, Linux, WSL, native Windows, the dev container, Claude Code on the web, devenv |
| `docs/claude-code.md` | what `.claude/` configures (permissions, sandbox, hook, rules, skills, agent, plugins) and where it does not apply |
| `justfile` | every developer and CI task; `just` lists them |
| `rust-toolchain.toml`, `rustfmt.toml`, `clippy.toml`, `.config/nextest.toml`, `deny.toml` | toolchain, formatting, lint, test runner and supply-chain policy |
| `.cargo/config.toml` | the only place for rustflags: the static CRT and Control Flow Guard on Windows |
| `scripts/setup.sh`, `scripts/setup.ps1` | install and update the toolchain and tools (macOS, Linux, WSL, containers, cloud; native Windows), every download pinned and sha256-checked |
| `scripts/lint-powershell.ps1`, `PSScriptAnalyzerSettings.psd1` | PSScriptAnalyzer over `scripts/*.ps1`, checked against Windows PowerShell 5.1 |
| `scripts/repo-settings.sh`, `.github/rulesets/*.json` | the GitHub settings files cannot carry: the `main`, `release tags` and `release tags locked` rulesets, the `release` environment, secret scanning, Actions policy, immutable releases |
| `scripts/check-rulesets.sh` | fails when `ci.yml`'s job names and the ruleset's required checks drift apart |
| `.github/workflows/release.yml`, `scripts/changelog-section.sh`, `scripts/release-check.sh`, `scripts/package-release.sh`, `scripts/render-cask.sh`, `.github/homebrew/cask.rb.tmpl`, `docs/releasing.md` | the release pipeline and its runbook |
| `.github/workflows/*.yml` (the rest) | CI, CodeQL, dependency review, Scorecard, advisories, secret scan, zizmor, labels, the bootstrap smoke test, template cleanup |
| `.github/ISSUE_TEMPLATE/`, `.github/PULL_REQUEST_TEMPLATE.md`, `.github/CODEOWNERS`, `.github/labels.yml` | issue forms, the PR template, the default reviewer, the label list |
| `renovate.json` | dependency updates: the shared preset plus this repository's managers and rules |
| `bacon.toml`, `.githooks/pre-commit`, `devenv.nix`, `devenv.yaml` | `just watch`, the opt-in commit hook (`just hooks`), the optional Nix environment |
| `.devcontainer/`, `.vscode/` | the dev container (VS Code, Codespaces); shared editor settings and recommended extensions |
| `benches/` | criterion benchmarks (`just bench`) |
| `.claude/settings.json`, `.claude/hooks/session-start.sh` | permissions, the sandbox, plugins, and the hook that sets up Claude Code on the web sessions |
| `.claude/skills/release/`, `.claude/skills/add-dependency/`, `.claude/skills/rust-lsp/` | `/release X.Y.Z`; the checklist before a new crate; rust-analyzer with clippy as its check |
| `.claude/agents/security-reviewer.md` | a read-only subagent that reviews a diff for security problems |

## Session protocol

1. Start from the latest `main` on a branch; `main` is protected (pull
   requests only, squash merges, signed commits, CI must pass). Merge only
   when the user asks.
2. Work in small commits (Conventional Commits: `feat:`, `fix:`, `docs:`,
   `chore:`, ...). Run `just check` before every commit; if a tool is
   missing, `just setup` (idempotent), then `just doctor`. Never leave the
   tree red.
3. Every commit and tag is signed. If signing fails, stop and report it;
   never `--no-gpg-sign`.
4. Push early and open the pull request as a draft. `shuck` (enabled in
   `.claude/settings.json`) reports CI failures on it as they happen: act on
   them, never poll CI in a shell.
5. For a user-visible change, add a line under `## Unreleased` in
   `CHANGELOG.md`, and update `README.md` when a user would need to know.
6. For every real bug found, add a test that fails without the fix.
7. Stop and ask when a decision is the user's: a new dependency (the
   `add-dependency` skill), a behaviour nothing specifies, a change of scope,
   or loosening a lint, a deny rule or a ruleset to make something pass.
8. Use the rust-analyzer LSP tools (`.claude/skills/rust-lsp`) when
   available: diagnostics after edits, find-references before renaming or
   changing a signature.

## Toolchain

- **Rolling nightly** via `rust-toolchain.toml` (with `rustfmt`, `clippy`,
  `rust-analyzer`, `rust-src`). `just setup` installs it and updates it to
  the latest nightly. Nightly is for rustfmt's `imports_granularity` and
  `group_imports` and clippy's newest `nursery` lints, not for the code: no
  `#![feature]` (`.claude/rules/rust.md`), so `cargo install --git` and the
  `stable` CI job keep working on stable.
- **CI installs a fresh nightly; a session's may be days older**, so
  `just check` can pass on code CI rejects. When CI is red on a lint and the
  tree is green here, `rustup update nightly` first, then reproduce with
  `just clippy`.
- When a new nightly breaks the build, pin `channel = "nightly-YYYY-MM-DD"`
  to the last good date, say so here, and unpin once it is fixed upstream.
  The weekly CI run exists to catch that before a pull request does.
- Edition 2024, no `rust-version` (`.claude/rules/rust.md` says why).

## Commands

Before `just` exists on a machine: `scripts/setup.sh`, or on native Windows
`powershell -ExecutionPolicy Bypass -File scripts\setup.ps1`
(`docs/dev-station.md`). Then:

```
just                     # list the recipes
just check               # fmt --check, strict clippy, nextest, doctests: before every commit
just ci                  # check + rustdoc, shellcheck, PSScriptAnalyzer and audit: the linux CI job
just lint | audit        # fmt --check + clippy (the pre-commit hook) | cargo-deny, cargo-shear, actionlint, zizmor
just fmt | fmt-check | clippy | test [args] | doctest | docs | coverage [args] | bench [args]
just deny | shear | outdated | actionlint | zizmor | lint-shell | lint-powershell
just build | build-release | run [args] | install | clean
just setup [--all]       # install or update the toolchain and tools (Windows: just setup -All)
just doctor              # report the tools; exits 1 when one that check or ci needs is missing
just hooks               # opt in to .githooks/pre-commit
just watch               # bacon on every save: for humans, it never exits
just release-check X.Y.Z | tag X.Y.Z   # maintainers, macOS, Linux or WSL only
just check-rulesets      # ci.yml's job names match the main ruleset's required checks
```

The required checks are four `ci.yml` jobs: `linux (nightly)` (`just ci`),
`macos (nightly)` (`just check`), `windows (nightly)` (`just check` and
`just lint-powershell`) and `stable` (`cargo +stable test`).

## Rules by area

- `.claude/rules/rust.md` (`src/`, `tests/`, `benches/`, `Cargo.toml`, `clippy.toml`, `rustfmt.toml`, `deny.toml`): strict lints and no panics, comments and docs, the crate table.
- `.claude/rules/github-workflows.md` (`.github/`): pinning, token permissions, injection, caches, required checks, rulesets.
- `.claude/rules/scripts.md` (`scripts/`, `.githooks/`, `.claude/hooks/`, `.devcontainer/`, `justfile`): portable bash, PowerShell 5.1, pinned downloads, recipe and hook conventions.
- `.claude/rules/release.md` (`CHANGELOG.md`, `release.yml`, `.github/homebrew/`, the release scripts): the changelog heading, the workflow's contract, the declarative cask.

## Security invariants

The ones a change most often breaks; `docs/security.md` says what each one
defends against.

- Every GitHub Action is pinned to a full commit SHA with a `# vX.Y.Z`
  comment; container images are pinned by digest.
- `permissions: {}` at the workflow level, and each job grants only what it
  needs, with a comment per permission.
- `persist-credentials: false` on every checkout that does not push.
- No `${{ }}` inside `run:`: pass values through `env:` and quote them.
- No cache in `release.yml`, and no write token in a job that runs
  `cargo build` or CodeQL's Rust extraction.
- Never set `RUSTFLAGS`, in a workflow, a script or an instruction: it
  replaces `.cargo/config.toml`'s rustflags, and the Windows builds silently
  lose the static CRT and Control Flow Guard.
- Every download is pinned and sha256-checked; never `curl | sh` or
  `irm | iex`.
- No new dependency (crate, action or tool) without asking.
- Never read or commit secrets (`.env` files, `secrets/`, SSH, GPG, cloud,
  cargo and `gh` credentials). The deny rules in `.claude/settings.json`
  block reading them; do not weaken those rules, the sandbox settings or the
  ask rules, and do not work around them.

## Claude Code setup

`.claude/settings.json` denies reading secrets, `cargo publish` and its
siblings, and force pushes; asks before tags, tag pushes (`--tags`,
`--follow-tags`, a `vX.Y.Z` ref), releases, any unsandboxed command and
`scripts/repo-settings.sh`; allows by exact name the `just` recipes that
are safe to run unprompted (a recipe that takes arguments only without
them; `watch`, `install`, `hooks`, `release-check` and `tag` are left out
on purpose), and a new recipe gets a rule only if it writes nothing
outside the tree and sets up nothing that runs later; and runs shell
commands in a sandbox that writes only the tree (not the paths that run
without anyone building: `.githooks/`, `.claude/hooks/`, `.claude/skills/`,
`.vscode/`) and cargo's caches in `~/.cargo` (`registry`, `git`,
`advisory-dbs` and its lock and cache files, never `~/.cargo` itself),
and reaches only crates.io,
static.rust-lang.org, github.com and its release download hosts. A
`denyWrite` entry must name a path that exists (Linux puts a placeholder
file at a missing one). The sandbox holds only the commands Claude runs:
rust-analyzer (rust-lsp), hooks and later builds run tree code outside it.
Its SessionStart hook runs `scripts/setup.sh` in Claude Code on the web
sessions and nothing elsewhere. Hand diffs that touch `.github/`,
`scripts/`, `.claude/`, `deny.toml` or dependencies to the
`security-reviewer` agent. Enable more plugins from the `justanotherspy`
marketplace in `.claude/settings.json`, not per user. `docs/claude-code.md`
covers all of it, personal overrides, and what differs in cloud sessions
(no sandbox, no allow rules, tag pushes refused).

## Release process

A release is a signed, annotated `vX.Y.Z` tag on `main`; `release.yml` builds
six targets, attaches every asset to a draft, publishes it, and stops once,
before the Homebrew cask is pushed, for the maintainer's approval. The release
PR bumps `Cargo.toml` and dates the `## Unreleased` section; then
`just release-check X.Y.Z` and `just tag X.Y.Z`. The maintainer pushes the
tag and approves the cask; Claude never pushes a release tag, and a tag is
never moved (a fix is a new version). `/release X.Y.Z` walks it,
`.claude/rules/release.md` holds the rules and `docs/releasing.md` is the
runbook.
