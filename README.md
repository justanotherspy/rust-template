# rust-template

[![CI](https://github.com/justanotherspy/rust-template/actions/workflows/ci.yml/badge.svg)](https://github.com/justanotherspy/rust-template/actions/workflows/ci.yml)
[![OpenSSF Scorecard](https://api.scorecard.dev/projects/github.com/justanotherspy/rust-template/badge)](https://scorecard.dev/viewer/?uri=github.com/justanotherspy/rust-template)
[![Licence: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)

A Rust command-line tool. For now it is a placeholder that prints a
greeting.

<!-- TEMPLATE:START -->
## Using this template

This repository is a GitHub [template repository][template-docs] for Rust
command-line tools, set up the way the other `justanotherspy` tools
([garnish], [garlic], [go-template]) are built and shipped.

### What you get

| Area | What you get |
| --- | --- |
| Practices | The lints, tools and crates from [namtao.com/rust][namtao-rust] and [My 2026 Rust Toolkit][namtao-toolkit], each explained and cited in [`docs/rust-practices.md`](docs/rust-practices.md), which generated repositories keep |
| Task runner | [`just`](https://just.systems) on every OS: one `justfile` whose recipes run on macOS, Linux, WSL and native Windows (the release recipes need bash); `just doctor` says which tools are missing |
| Dev station | One setup command per platform, with pinned, sha256-checked downloads: macOS, Linux and WSL (`scripts/setup.sh`), native Windows 11 on x64 and arm64 (`scripts/setup.ps1`), a devcontainer for VS Code and Codespaces, and Claude Code on the web (a SessionStart hook). See [`docs/dev-station.md`](docs/dev-station.md) |
| Toolchain | Rolling **nightly** via `rust-toolchain.toml` (rustfmt, clippy, rust-analyzer, rust-src), edition 2024, installed and updated by `just setup`; an optional `devenv.nix` |
| Code | A clap + color-eyre CLI skeleton (`src/cli.rs`), a pure example module (`src/greet.rs`), unit, doc and end-to-end tests |
| Lints | clippy `pedantic` + `nursery` denied, every panic path denied outside tests, `unsafe` forbidden, nightly-only rustfmt options |
| Tests | cargo-nextest (`.config/nextest.toml`), doctests, rustdoc `-D warnings`, cargo-llvm-cov coverage, criterion benchmarks (`benches/`) |
| Inner loop | bacon (`just watch`) and an opt-in fmt + clippy pre-commit hook (`just hooks`) |
| Supply chain | cargo-deny (`deny.toml`), cargo-shear (unused dependencies), Renovate from the shared [`justanotherspy/renovate`][renovate] preset, every action pinned to a commit SHA |
| CI | Four required checks on every pull request and push to `main`, plus a weekly run to catch a breaking nightly: `linux (nightly)` (`just ci`), `macos (nightly)` (`just check`), `windows (nightly)` (`just check` and the PowerShell lint) and `stable` (the tests on stable Rust). Coverage is reported, not required |
| Security and smoke tests | CodeQL for Rust and the workflows (the `main` ruleset blocks a merge that adds an error alert or a high-or-higher security alert), dependency review, OpenSSF Scorecard, zizmor, TruffleHog, a daily `cargo deny check advisories`, and a bootstrap test that runs the setup scripts on fresh Ubuntu, macOS and Windows machines. [`docs/security.md`](docs/security.md) is the threat model |
| Release | A signed `vX.Y.Z` tag builds six targets (static musl Linux, macOS and Windows, each x86_64 and aarch64) with `cargo auditable`, adds a CycloneDX SBOM and (on public repositories) build provenance and SBOM attestations, attaches everything to a draft before publishing it (so it works with immutable releases), and, after your approval, pushes a Homebrew cask to [`justanotherspy/homebrew-tap`][tap] with a short-lived octo-sts token. See [`docs/releasing.md`](docs/releasing.md) |
| Repository settings | Rulesets as JSON in `.github/rulesets/` and `scripts/repo-settings.sh`, which applies them with the merge, security, Actions and release environment settings |
| Claude Code | `CLAUDE.md`, permission rules and a sandbox in `.claude/settings.json`, path-scoped rules, skills (`/release`, `add-dependency`, a rust-analyzer plugin), a read-only security-reviewer agent, and the `shuck` plugin from the [`justanotherspy/claude-plugins`][plugins] marketplace. See [`docs/claude-code.md`](docs/claude-code.md) |

### Generate a repository

1. **Use this template, then Create a new repository.** Leave *Include all
   branches* off: only the default branch is needed, and branches created
   from a template have unrelated histories, so they cannot be merged back.
   The new repository starts from a single commit.
2. Name it after the tool. The name becomes the crate, the binary and the
   cask, so it must be a valid crate name: ASCII letters, digits, `-` and
   `_`, starting with a letter. The cleanup workflow refuses any other name.
3. The **Template Cleanup** workflow runs on that first commit. It rewrites
   `justanotherspy/rust-template`, `rust-template`, `rust_template` and
   `RUST_TEMPLATE` to the new names in every text file outside
   `.github/workflows/`, points `CODEOWNERS` at the new owner (at the
   account that generated the repository, when the owner is an
   organization), deletes the template-only blocks like this one, re-sorts
   `Cargo.lock`, and opens a pull request whose description is a checklist.
   For it to open the pull request, *Settings, Actions, General, Allow
   GitHub Actions to create and approve pull requests* must be on;
   otherwise it pushes the branch and puts a compare link and the checklist
   in the run's summary.
4. Optional: add a `TEMPLATE_CLEANUP_TOKEN` secret and run the workflow
   again from the Actions tab. The workflow replaces its branch and updates
   the pull request; with the token it can also delete itself in the pull
   request, and CI runs on the pull request (GitHub runs no workflows for a
   pull request opened with `GITHUB_TOKEN`). Make the secret a fine-grained
   personal access token limited to the new repository, with *Contents*,
   *Pull requests* and *Workflows* set to read and write and a short expiry
   (7 days, say). Once the pull request has merged, delete the secret and
   revoke the token; the checklist reminds you.
5. Work through the pull request's *Before merging* list: set `description`
   in `Cargo.toml` (it becomes the cask's description), without the token
   delete `.github/workflows/template-cleanup.yml` (which also starts CI),
   and under an organization point `CODEOWNERS` at a user or team with
   write access. Then merge.

### After generating

A template copies files, not settings. After the merge, work through the
pull request's *After merging, once* list. It covers:

- **`scripts/repo-settings.sh`**: as an admin of the repository, with `gh`
  and `jq`, review `scripts/repo-settings.sh --dry-run`, then run it. It
  sets squash-only merging with auto-merge (Renovate merges through it),
  secret scanning and push protection, the dependency graph with Dependabot
  alerts, private vulnerability reporting, CodeQL default setup off (since
  `codeql.yml` is the advanced setup), actions pinned to full commit SHAs, a
  read-only workflow token, the three rulesets in `.github/rulesets/`
  (`main`, `release tags` and `release tags locked`), the `release`
  environment and immutable releases. A setting the plan does not offer is
  skipped with a warning.
- **The `release` environment's reviewer**: the script makes the account
  `gh` is signed in as the required reviewer (`--reviewer <login>` names
  another). On GitHub Free, Pro and Team, required reviewers work only in
  public repositories.
- **The Homebrew tap's trust policy**: add
  `.github/chainguard/<repo>.sts.yaml` to [`justanotherspy/homebrew-tap`][tap]
  with `contents: write` for the immutable OIDC subject
  `repo:justanotherspy@<owner id>/<repo>@<repo id>:environment:release`, and
  list the cask in the tap's README. The pull request prints the exact
  subject; [`docs/releasing.md`](docs/releasing.md) (*One-time repository
  state*) has a `gh api` command that prints it too.
- **Immutable releases**: the script turns them on; the release workflow is
  built for them.
- **Renovate**: check that the Renovate app covers the new repository;
  `renovate.json` extends the shared preset.
- **Windows machines**: [`docs/dev-station.md`](docs/dev-station.md) covers
  Dev Drive and where a WSL checkout belongs.

On a private repository, CodeQL and dependency review need GitHub Code
Security and run only once the repository variable `CODE_SECURITY` is
`true`; Scorecard does not run, and releases skip the attestations and the
cask.

[template-docs]: https://docs.github.com/en/repositories/creating-and-managing-repositories/creating-a-template-repository
[garnish]: https://github.com/justanotherspy/garnish
[garlic]: https://github.com/justanotherspy/garlic
[go-template]: https://github.com/justanotherspy/go-template
[renovate]: https://github.com/justanotherspy/renovate
[tap]: https://github.com/justanotherspy/homebrew-tap
[plugins]: https://github.com/justanotherspy/claude-plugins
[namtao-rust]: https://www.namtao.com/rust/
[namtao-toolkit]: https://www.namtao.com/rust-toolkit-2026/
<!-- TEMPLATE:END -->

## Install

With [Homebrew](https://brew.sh), on macOS and Linux:

```sh
brew install --cask justanotherspy/tap/rust-template
```

The cask strips macOS's quarantine flag, since the binaries are not
notarized. If you download a release archive by hand instead and macOS
blocks it:

```sh
xattr -dr com.apple.quarantine "$(command -v rust-template)"
```

Each release on the [releases page](https://github.com/justanotherspy/rust-template/releases)
has archives for six targets: Linux and macOS as `.tar.gz`, Windows as
`.zip`, each for x86_64 and aarch64 (arm64). The Linux builds are static
(musl), so they run on any distribution. Each archive holds the binary,
`LICENSE` and `README.md`, and has a `.sha256` file beside it; put the
binary somewhere on your `PATH`. [Verifying a download](docs/releasing.md#verifying-a-download)
shows how to check the checksum, the build provenance and the dependency
list embedded in the binary.

From source, with [Rust](https://rustup.rs) installed (stable is enough):

```sh
cargo install --locked --git https://github.com/justanotherspy/rust-template
```

## Usage

```sh
rust-template                     # Hello, world!
rust-template greet Ferris        # Hello, Ferris!
rust-template greet --shout       # HELLO, WORLD!
RUST_TEMPLATE_NAME=Ferris rust-template greet
rust-template --help
```

## Development

One command sets up a machine, and running it again updates it:

```sh
scripts/setup.sh                                            # macOS, Linux, WSL
```

```powershell
powershell -ExecutionPolicy Bypass -File scripts\setup.ps1  # native Windows
```

The devcontainer and Claude Code on the web run the setup on their own.
Then:

```sh
just doctor   # what is installed; exits 1 while a tool just check or just ci needs is missing
just check    # fmt --check, strict clippy, tests and doctests: run before every commit
just ci       # what the Linux CI job runs (needs `just setup --all`, or `-All` on Windows)
just hooks    # optional: fmt --check + clippy before every commit
```

| recipe | what it does |
| --- | --- |
| `just` | list every recipe |
| `just check` | `fmt-check`, `clippy`, `test` and `doctest` |
| `just ci` | `check`, then rustdoc with warnings as errors, shellcheck, PSScriptAnalyzer, cargo-deny, cargo-shear, actionlint and zizmor |
| `just test [args]` | the tests through cargo-nextest; arguments go to nextest |
| `just watch` | bacon: strict clippy on every save (`t` tests, `r` run) |
| `just coverage [args]` | line coverage through cargo-llvm-cov (`just coverage --html`) |
| `just bench [args]` | criterion benchmarks; HTML report in `target/criterion/` |
| `just outdated` | dependencies with newer versions |
| `just setup [--all]` | install or update the toolchain and tools (`-All` on Windows) |

[docs/dev-station.md](docs/dev-station.md) covers each platform, the
devcontainer and troubleshooting, and [docs/claude-code.md](docs/claude-code.md)
the checked-in Claude Code setup. [docs/rust-practices.md](docs/rust-practices.md)
explains why each lint, tool and crate is here. See
[CONTRIBUTING.md](CONTRIBUTING.md) for the workflow and
[CLAUDE.md](CLAUDE.md) for the conventions.

## Releasing

A release is a signed `vX.Y.Z` tag on `main`: `just release-check X.Y.Z`,
`just tag X.Y.Z`, then `git push origin vX.Y.Z`. The Release workflow builds,
attests and publishes the release, then waits for the maintainer's approval
before it pushes the Homebrew cask. [docs/releasing.md](docs/releasing.md)
is the runbook.

## Security

Report vulnerabilities privately, as [SECURITY.md](SECURITY.md) describes;
please do not open a public issue for them. SECURITY.md also lists the
hardening in place and how to verify a release, and
[docs/security.md](docs/security.md) is the threat model behind it.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). Everyone taking part agrees to the
[Code of Conduct](CODE_OF_CONDUCT.md); [SUPPORT.md](SUPPORT.md) says where
to ask questions.

## Licence

[MIT](LICENSE)
