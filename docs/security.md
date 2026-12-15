# Security design

The threat model and design record for rust-template: what it protects, the
threats it was built against, the control for each and the file that
implements it, the options considered and not taken, and what is not yet
proven. `SECURITY.md` is the reporting policy and the short list.
[releasing.md](releasing.md), [claude-code.md](claude-code.md) and
[dev-station.md](dev-station.md) explain the release pipeline, the Claude
Code setup and the dev stations in full; this page links to them rather than
repeating them.

<!-- TEMPLATE:START -->
A repository generated from the template keeps this page. It describes the
generated project too, once `scripts/repo-settings.sh` has applied the
settings that files cannot carry.
<!-- TEMPLATE:END -->

## What we protect

| asset | why it matters |
|---|---|
| People who run the released binaries | The archives on the release page and the Homebrew cask in `justanotherspy/homebrew-tap` run on their machines with their privileges. |
| The maintainer's machine and credentials | SSH and GPG keys (commit and tag signing), the `gh` token, cargo and cloud credentials. Development runs other people's code (build scripts, proc macros) and a Claude Code agent on that machine. |
| The repository and its release pipeline | `main`, the `v*` release tags, the release workflow and the tap it pushes to. Whoever controls them controls what users install. |

Trusted, not defended against: GitHub (Actions, its runners and images, OIDC,
attestations), crates.io, static.rust-lang.org, Sigstore and Homebrew. A
compromised maintainer GitHub account defeats most of the controls below
(see [Known limitations](#known-limitations)).

## Threats and controls

### A compromised dependency

A crate in the graph, new or updated, carries malicious code (its build
script or proc macro runs at build time on every machine that builds it) or
a known vulnerability.

| control | where |
|---|---|
| A new crate is the maintainer's decision, made after checking its maintenance, licence, features and size | `.claude/rules/rust.md`, `.claude/skills/add-dependency/SKILL.md` |
| RustSec advisories fail the check, including unmaintained and unsound crates anywhere in the graph and yanked versions; an ignore needs an id, a reason and an expiry | `deny.toml`, `just deny` (in `just ci`) |
| A licence allow-list, no wildcard versions, and crates.io as the only source (no git dependencies, no other registry) | `deny.toml` |
| Advisories re-checked daily against the committed lockfile, not only when CI runs | `.github/workflows/advisories.yml` |
| Each pull request's dependency changes checked against GitHub's advisory database (any severity, every scope) and the same licence list | `.github/workflows/dependency-review.yml` |
| `Cargo.lock` committed, and every build uses `--locked` | `justfile`, `.github/workflows/release.yml` |
| A declared dependency that no code uses fails CI | `just shear` |
| Updates arrive as Renovate pull requests that must pass the required checks | `renovate.json`, `.github/rulesets/main.json` |
| Build scripts hold no write token in CI, and run inside the sandbox when Claude runs them in a Claude Code session (rust-analyzer, hooks and later builds run them outside it: [claude-code.md](claude-code.md#what-the-sandbox-does-not-cover)). CodeQL's Rust extraction runs them too, so its `analyze` job has no `security-events` permission: it keeps its results as an artifact, and an `upload` job that runs nothing from the repository sends them to code scanning | the workflows' `permissions`, `.github/workflows/codeql.yml`, `.claude/settings.json` |
| Users can audit a binary's exact dependency list after the fact | `cargo auditable` in `release.yml` |

### A compromised or retagged action or tool

An action's tag is moved to other code, a workflow references an impostor
commit, or a downloaded tool is swapped.

| control | where |
|---|---|
| Every action pinned to a full commit SHA with a version comment, and the repository requires SHA pins | `.github/workflows/*.yml`, `scripts/repo-settings.sh` |
| zizmor audits the workflows offline in `just ci` and online (impostor commits, ref and version mismatches, known-vulnerable actions) in its own workflow; actionlint lints them | `justfile`, `.github/workflows/zizmor.yml` |
| CI tools come from `taiki-e/install-action`, whose manifests carry a SHA-256 per download, with `fallback: none` so nothing unchecked is installed | `ci.yml`, `release.yml` |
| actionlint is downloaded at a pinned version and checked against its SHA-256 | `ci.yml` |
| TruffleHog's scanner image is pinned by digest (`tag@sha256:...`) on the action's own release, and Renovate moves the action and the image together, in one pull request that waits for the maintainer | `secret-scan.yml`, `renovate.json` |
| Renovate proposes a new action release only once it is seven days old (TruffleHog's is proposed at once, with a pending `renovate/stability-days` check: merge it only once that check is green), and an update that moves a pinned action tag to other code (same version, new commit) waits for the maintainer instead of automerging | `renovate.json` |
| Container images and dev container features pinned by digest | `bootstrap.yml`, `.devcontainer/devcontainer.json` |
| The setup scripts check every download against a pinned SHA-256 before running it; rustup comes from the pinned `rustup-init`, never from a piped install script | `scripts/setup.sh`, `scripts/setup.ps1` |
| Scorecard scores pinning and token permissions on the default branch | `scorecard.yml` |

### A poisoned cache

A cache entry written by one run carries tampered build output into a later
one.

| control | where |
|---|---|
| The release workflow sets `cache-mode: none`, so no release job can restore or save the Actions cache | `release.yml` |
| CI saves its Rust cache only from `main` (`save-if`), so a pull request cannot write a cache that `main` reads, and tools are never restored from a cache (`cache-bin: false`) | `ci.yml` |
| Every other workflow that needs no cache sets `cache-mode: none` | `.github/workflows/*.yml` |

### A malicious pull request or workflow injection

A pull request, from a fork or a compromised branch, tries to run code with
a privileged token, or a title, branch name or body reaches a shell.

| control | where |
|---|---|
| No `pull_request_target` or `workflow_run` triggers, so a pull request from a fork runs with a read-only token and no secrets | `.github/workflows/*.yml` |
| No `${{ }}` inside `run:`: values reach scripts through `env:` | `.github/workflows/*.yml`, `.claude/rules/github-workflows.md` |
| `permissions: {}` in every workflow, and each job grants what it needs with a comment; the default workflow token is read-only and cannot approve pull requests | the workflows, `scripts/repo-settings.sh` |
| `persist-credentials: false` on every checkout that does not push, so build scripts cannot read the token from `.git/config` | the workflows |
| `main` takes pull requests only (squash, linear history, signed commits, resolved threads), needs the four CI checks, and blocks on a CodeQL error or high-or-higher security alert; the ruleset has no bypass actors | `.github/rulesets/main.json` |
| CodeQL analyses the workflows as well as the Rust code | `.github/workflows/codeql.yml` |
| actionlint and zizmor run in the required `linux (nightly)` job, and required-check names cannot drift from the job names unnoticed | `just ci`, `scripts/check-rulesets.sh` |

### Stolen or leaked tokens

| control | where |
|---|---|
| The release stores no long-lived secret: the cask push exchanges the job's OIDC token with octo-sts for a token scoped to the tap, valid for that run and revoked after it | `release.yml` (`publish cask (approval)`) |
| The tap's trust policy names this repository's immutable OIDC subject (numeric owner and repository IDs) and its `release` environment, so only an approved run of this repository gets that token | [releasing.md](releasing.md#one-time-repository-state) |
| The `release` environment requires the maintainer's approval, allows no administrator bypass and accepts only `v*` tags; `verify tag` checks all three on public repositories before anything is built | `scripts/repo-settings.sh`, `release.yml` |
| The template cleanup's optional `TEMPLATE_CLEANUP_TOKEN` is a fine-grained token for the one new repository with a short expiry, and the cleanup pull request asks for the secret to be deleted and the token revoked once it merges | `.github/workflows/template-cleanup.yml`, `README.md` |
| `id-token: write` only in the jobs that sign or federate (attestations, the cask push, Scorecard), and `contents: write` only in the jobs that write to the repository (the release jobs that edit the release, and the one-shot template cleanup workflow until it is deleted) | the workflows |
| Credentials on the maintainer's machine are unreadable to Claude Code (deny rules) and to sandboxed commands (`denyRead`); a command that needs them runs outside the sandbox only after approval | `.claude/settings.json` |

### A tampered release asset

| control | where |
|---|---|
| A release starts from a signed, annotated tag on `main`; `verify tag` checks the version, the lockfile, the changelog and that the tag is on `main` | `release.yml`, `scripts/release-check.sh` |
| Only administrators create `v*` tags, and nobody can move, delete or push an unsigned one | `.github/rulesets/tags.json`, `.github/rulesets/tags-locked.json` |
| Build jobs build from the tag alone: no cache, no write token, no `RUSTFLAGS` | `release.yml` |
| Checksums are written when packaging and re-verified (`sha256sum --check --strict`) with the exact expected file set before upload; uploads go only to a release that is still a draft | `scripts/package-release.sh`, `release.yml` (`attest and attach assets`) |
| The draft is published only when it holds exactly the expected assets, each byte for byte the file this run built (compared with the run's own artifacts); immutable releases then freeze its assets and tag, and GitHub adds its own release attestation | `release.yml` (`publish pre-release`), `scripts/repo-settings.sh` |
| SLSA build provenance and an SBOM attestation on public repositories, with the provenance bundle attached as an asset | `release.yml` |
| The cask is rendered from the published archives, each checked against its published `.sha256`; `brew fetch` verifies the digest with tap trust left on (`brew trust --cask` trusts that one cask); the push waits for approval | `scripts/render-cask.sh`, `release.yml` |
| An older version (a late tag) still releases, but never replaces a newer cask in the tap or takes *Latest* | `release.yml` (`publish cask (approval)`, `mark latest`) |
| Users can check the checksum, the provenance, the release attestation and the embedded dependency list | [releasing.md](releasing.md#verifying-a-download) |

### A Claude Code session or a build script running something it should not

An agent follows an injected instruction, or a dependency's build script or
a test does more than build and test. [claude-code.md](claude-code.md) has
the details.

| control | where |
|---|---|
| Shell commands, and every program they start, run in an OS sandbox (Seatbelt on macOS, bubblewrap on Linux and WSL2) | `.claude/settings.json` (`sandbox`) |
| Sandboxed writes reach the working tree and cargo's caches in `~/.cargo` (`registry`, `git`, `advisory-dbs` and its lock and cache files), but not the rest of `~/.cargo` (`bin/`, `env`, `config.toml`), `~/.rustup`, or the tree's files that run without anyone building (`.githooks/`, `.claude/hooks/`, `.claude/skills/`, `.vscode/`). The rest of the tree, build configuration included, stays writable: a build runs the tree's code outside the sandbox anyway, and denying more breaks git inside it ([claude-code.md](claude-code.md#the-sandbox)) | `.claude/settings.json` |
| The sandbox reaches crates.io, static.rust-lang.org, github.com and its release download hosts; any other host prompts | `.claude/settings.json` |
| Deny: reading or editing secrets, `cargo publish`, `login`, `logout`, `owner` and `yank`, and force pushes | `.claude/settings.json` |
| Ask: any unsandboxed command, `git tag`, tag pushes (`--tags`, `--follow-tags`, a `refs/tags/` or `vX.Y.Z` ref), `gh release`, `just tag` and `scripts/repo-settings.sh` | `.claude/settings.json` |
| `just` recipes are allowed by exact name only, so `just --command`, `just --shell`, `just -f` and recipe arguments prompt outside the sandbox | `.claude/settings.json` |
| `publish = false`, so an accidental publish fails whatever the rules say | `Cargo.toml` |
| Claude never pushes a release tag, and Claude Code on the web refuses tag pushes | `.claude/rules/release.md`, `.claude/skills/release/SKILL.md` |
| The SessionStart hook acts only in Claude Code on the web, and only runs the pinned setup script | `.claude/hooks/session-start.sh` |
| A read-only subagent reviews security-sensitive diffs | `.claude/agents/security-reviewer.md` |
| The git hook is opt-in and only runs `just pre-commit` | `.githooks/pre-commit`, `just hooks` |
| On Windows, crates and build output stay under Defender's scan: no exclusions, a Dev Drive for speed instead | [dev-station.md](dev-station.md#dev-drive) |

### Secrets committed to the repository

| control | where |
|---|---|
| `.env` and `.env.*` (except `.env.example`) and per-user Claude Code settings and notes are ignored | `.gitignore` |
| TruffleHog scans the commits of every push to `main` and every pull request, and fails on a verified or an unverifiable credential | `.github/workflows/secret-scan.yml` |
| GitHub secret scanning, with push protection and non-provider patterns | `scripts/repo-settings.sh` |
| Claude Code cannot read or edit `.env` files or the repository's top-level `secrets/` | `.claude/settings.json` |

A leaked secret stays in git history: revoke it, do not just delete the
file.

### Bugs in the binary itself

| control | where |
|---|---|
| `unsafe` forbidden; clippy's pedantic and nursery groups and every panic path denied outside tests | `Cargo.toml`, `clippy.toml` |
| Overflow checks on, and `panic = "abort"`, in release builds | `Cargo.toml` |
| CodeQL's security-extended queries over the Rust code | `.github/workflows/codeql.yml` |
| Windows MSVC builds: static CRT and Control Flow Guard, with ASLR and DEP from the linker's defaults | `.cargo/config.toml` |
| `RUSTFLAGS` is never set, since it would replace those flags | `.claude/rules/*.md` |

## Repository settings

A template copies files, not settings. `scripts/repo-settings.sh` applies
these once per repository (idempotent; run it with `--dry-run` first). A
setting the plan or visibility does not offer is a warning, not a failure.
On a public repository, where every plan offers them, a refused ruleset,
`release` environment or immutable releases setting stops the script.

| setting | effect |
|---|---|
| rulesets | `main`, `release tags` and `release tags locked`, from `.github/rulesets/` |
| `release` environment | the maintainer as required reviewer, self-review allowed (one maintainer), no administrator bypass, `v*` tags only |
| immutable releases | a published release's assets and tag are frozen |
| secret scanning | with push protection and non-provider patterns |
| dependency graph and Dependabot alerts | dependency review needs the graph; Renovate reads the alerts |
| private vulnerability reporting | where `SECURITY.md` sends reports |
| CodeQL default setup | off, since `codeql.yml` is the advanced setup |
| Actions | SHA pinning required; the workflow token read-only and unable to approve pull requests |
| merges | squash only, branches deleted on merge, auto-merge allowed for Renovate |

## Options considered and not taken

| option | why not |
|---|---|
| dist (cargo-dist) for releases | It generates and owns the release workflow (hand edits need `allow-dirty`), publishes a Homebrew formula with a long-lived tap token, and its GitHub attestations are experimental. The hand-written workflow keeps draft-then-publish, the approval gate and octo-sts. |
| A long-lived token for the tap | A stored secret that does not expire and works from any job that can read it. An octo-sts token exists for one approved run. |
| A Homebrew formula instead of a cask | Homebrew uses formulae for software it builds from source (with bottles) and casks for prebuilt binaries, which these releases are. The cask installs exactly the release archives, which carry the checksums and attestations above, and the other tools in the tap ship as casks too. |
| `taiki-e/upload-rust-binary-action` | It uploads from the build job, which would then need `contents: write` while it runs build scripts. Packaging is `scripts/package-release.sh`; uploading is a separate job. |
| `EmbarkStudios/cargo-deny-action` | A Docker action that installs the whole nightly from `rust-toolchain.toml` inside its container on every run. cargo-deny comes from install-action's checksummed manifest instead. |
| `step-security/harden-runner` | A third-party agent with root on the runner that reports to a hosted service: it asks for more trust in another party than it removes. |
| An egress firewall (`NET_ADMIN`) in the dev container | It needs extra container capabilities, fails closed when `api.github.com/meta` is rate limited, covers IPv4 only, and still allows SSH anywhere ([dev-station.md](dev-station.md#devcontainer-and-codespaces)). Unattended runs belong in Anthropic's reference container or Claude Code on the web. |
| `sandbox.failIfUnavailable` | It would stop Claude Code from starting on native Windows and in most containers. There, commands run unsandboxed and the permission rules decide what prompts. |
| A writable `~/.rustup` in the sandbox | Toolchain binaries there run later outside the sandbox, so a build script that could write them could escape it. Installing or updating a toolchain runs outside the sandbox, behind a prompt. |
| `sandbox.excludedCommands` for `git commit` (signing) | Excluded commands run unsandboxed with full access. Each signed commit prompts instead. |
| Running the x86_64 macOS binary in the release | It is cross-built on Apple silicon and checked with `file` only. The job does not assume Rosetta on the runner, and an Intel runner would be one more macOS job per release for one `--version` check; the arm64 build of the same source does run. |
| `-Z build-std` for full Control Flow Guard coverage | The prebuilt standard library is not built with CFG, so CFG covers this crate and its dependencies only. Rebuilding std is an unstable cargo feature that would add its own failure modes to six release builds; not tried. |
| A stack protector | Nightly-only (`-Z stack-protector`; stable rejects `-C stack-protector`). Every build reads `.cargo/config.toml`'s rustflags, so the flag would break the `stable` job and a stable `cargo install --git`. With `unsafe` forbidden, the code it would guard is the standard library's and the dependencies'. |
| `/CETCOMPAT` (CET shadow stack) on Windows | It applies to x64 only, and marking the image compatible is a claim nobody has tested on CET hardware with enforcement on. A candidate once the Windows release builds have run for real. |
| A `rust-version` (MSRV) in `Cargo.toml` | MSRV-aware resolution would hold dependency updates back in a nightly-first project; the `stable` CI job proves the code builds on stable. |
| A required approving review on `main` | One maintainer cannot approve their own pull requests. `main` instead requires the checks and CodeQL and has no bypass at all (Scorecard reads any bypass as administrators being exempt). |
| One tag ruleset with an administrator bypass | A bypass covers every rule in its ruleset, so an administrator could push an unsigned tag or move one. Creation (with the bypass) is in `tags.json`; signatures, no update and no deletion (without one) are in `tags-locked.json`. |

## Known limitations

### By design

- **One maintainer.** No second person reviews a change or a release; the
  approval gate is self-approval. It stops a tag on its own, or automation,
  from changing what `brew install` gives people, not a compromised
  maintainer account.
- **Private repositories** get no attestations, no release environment
  check and no cask. CodeQL and dependency review run there only with
  GitHub Code Security (the `CODE_SECURITY` repository variable), Scorecard
  never runs, and on GitHub Free, Pro and Team required reviewers work only
  in public repositories.
- **No sandbox** on native Windows, usually none in the dev container, and
  none in Claude Code on the web (where the cloud VM is the boundary). On
  native Windows, allowed commands such as `just check` and `cargo` run build
  scripts with full access and no prompt. Use WSL2 for work that wants the
  sandbox.
- **Permission rules match command lines**, so they are not a security
  boundary, and the sandbox contains only the commands Claude runs.
  rust-analyzer (the rust-lsp plugin), hooks, the pre-commit hook and
  later terminal builds run the working tree's code, build scripts
  included, with full access. Anything a sandboxed command leaves in the
  tree, or in the unpacked crates under `~/.cargo/registry/src`, can run
  outside it later.
- **macOS binaries are not code-signed or notarized.** The cask removes the
  quarantine attribute, so the checksums and attestations are what vouch
  for them.
- **Control Flow Guard** covers this crate and its dependencies, not the
  prebuilt standard library.
- **CI caches** written by `main` are restored by pull request runs, so a bad
  commit on `main` could affect later CI runs (never a release).
- **Renovate automerges** non-major, digest and lockfile updates once the
  required checks pass (the shared preset; `scripts/repo-settings.sh`
  allows auto-merge for it). `renovate.json` keeps two kinds for the
  maintainer: an action whose pinned tag moved to other code, and
  TruffleHog's action and scanner image. A new action release waits seven
  days and a new crate three, but an action's age is its tag's commit date,
  which the publisher sets, so a backdated release is not held back. A pin
  stops a silent change, not a malicious release that is proposed and
  merged.
- **The tap** has the octo-sts app as a bypass actor on its `main` ruleset,
  so its protection rests on each publisher's trust policy.
- **zizmor's online audits** run only in CI; `just zizmor` is offline.

### Unverified until the first real run

- **Windows.** `scripts/setup.ps1` has not run on a real Windows machine:
  `bootstrap.yml`'s Windows jobs are its first run, including the
  PSScriptAnalyzer install under Windows PowerShell 5.1. The release's
  Windows builds are untested too: 7-Zip packaging from Git Bash on
  `windows-latest` and `windows-11-arm`, and install-action fetching
  cargo-auditable on `windows-11-arm`.
- **Immutable releases.** The settings page path (*Settings*, *General*,
  *Releases*) comes from GitHub's documentation; `scripts/repo-settings.sh`
  turns the setting on through the API.
- **A rejected approval.** That re-running `publish cask (approval)` later
  lets the maintainer approve after all is documented behaviour, not tested
  here.
- **BSD awk.** `scripts/check-rulesets.sh` was tested with mawk, not with
  macOS's awk.
- **The CodeQL split.** Without `security-events`, the `analyze` job should
  only warn where it cannot reach CodeQL's feature flags and status
  endpoints (that is what the action's source does), and results sent by
  the separate `upload` job should still satisfy the `main` ruleset's
  `code_scanning` rule. The first run shows both.
- **The sandbox and `~/.rustup`.** That `just check` works inside the sandbox
  on a real macOS or Linux machine with `~/.rustup` read-only. If it does
  not, the fallback is adding `~/.rustup` to `allowWrite`, at the cost
  described in the options above.
- **The narrowed `~/.cargo`.** That builds work with only cargo's caches
  writable was checked with bubblewrap on Linux, not with Seatbelt on
  macOS.
- **The x86_64 macOS binary** is checked with `file` only; nothing runs it
  before release.
- **The draft job** recognises an absent release by `gh`'s error text. If
  that text changes, the job fails rather than creating a second draft.
