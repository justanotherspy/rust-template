# Rust practices: what this project uses, and why

This project's tooling, lints and crate choices follow two write-ups by
Tris Oaten ([No Boilerplate](https://www.youtube.com/@NoBoilerplate)):

- **[Rust]** (namtao.com/rust): the strict clippy set, the test-only
  allowances, a personal standard library of crates, a devenv config, the
  typestate pattern, and how to read function signatures.
- **[My 2026 Rust Toolkit][toolkit]** (namtao.com/rust-toolkit-2026): the
  tools (rustup, cargo, clippy, bacon, nextest, cargo-generate, devenv and
  more), the standard library (color-eyre, itertools, criterion, rayon),
  and the go-to crates (serde, jiff, clap, reqwest, sqlx, and more).

This page maps each recommendation to where it lives in this repository and
explains the reasoning, so you can keep, change or drop it knowingly. It
also explains the choices that are not cited to either page: the task
runner, the release profile and platform hardening, the setup scripts and
the supply-chain policy. Quotations are from those two pages (spelling
lightly corrected). Where this project differs from them, the
[Deviations](#where-this-project-differs-and-why) section says how and why.

[Rust]: https://www.namtao.com/rust/
[toolkit]: https://www.namtao.com/rust-toolkit-2026/

## At a glance

| Practice | Here | Run it | Source |
| --- | --- | --- | --- |
| Rolling nightly toolchain with rust-analyzer | `rust-toolchain.toml` | `just setup` | [toolkit § Rustup][toolkit] |
| One task runner on macOS, Linux, WSL and Windows | `justfile` | `just` | this project |
| Strict clippy: `pedantic`, `nursery`, no panics | `Cargo.toml` `[lints]` | `just clippy`, `just lint` | [Rust § Strict Lints][Rust] |
| Panics allowed in unit tests only | `clippy.toml` | | [Rust § Strict Lints][Rust] |
| Background checking on save | `bacon.toml` | `just watch` | [toolkit § Bacon][toolkit] |
| nextest as the test runner | `.config/nextest.toml` | `just test`, `just doctest` | [toolkit § cargo-nextest][toolkit] |
| Line coverage | cargo-llvm-cov, the CI `coverage` job | `just coverage` | [toolkit § cargo-nextest][toolkit] |
| Statistics-driven benchmarks | `benches/`, criterion | `just bench` | [toolkit § Criterion][toolkit] |
| Clippy as a pre-commit hook | `.githooks/pre-commit` | `just hooks` | [toolkit § devenv `git-hooks`][toolkit] |
| Remove unused dependencies | cargo-shear in `just audit` (the Linux CI job) | `just shear` | [toolkit § Search & Add][toolkit] |
| See which crates can be updated | `devenv.nix` `enterShell` | `just outdated` | [toolkit § devenv `enterShell`][toolkit] |
| Supply-chain policy | `deny.toml`, `renovate.json`, the advisories and dependency review workflows | `just deny`, `just audit` | this project |
| Hardened release builds | `Cargo.toml` `[profile.release]`, `.cargo/config.toml` | `just build-release` | this project |
| Set up any machine the same way | `scripts/setup.sh`, `scripts/setup.ps1`, `.devcontainer/` | `just setup`, `just doctor` | this project |
| One-file, per-project dev environment | `devenv.nix`, `devenv.yaml` | `devenv shell` | [toolkit § Devenv][toolkit], [Rust § Rust Devenv][Rust] |
| color-eyre errors, clap derive arguments | `src/main.rs`, `src/cli.rs` | | [toolkit § Color-eyre, Clap][toolkit] |

`just check` (fmt, strict clippy, tests, doctests) is the gate to run before
every commit; `just ci` adds rustdoc, the script linters and the audits,
and is what the Linux CI job runs.

## Toolchain: rolling nightly

> "While you may stay on the stable version if you have very good reason, I
> have been using nightly since 2020. [...] This is rust, nightly builds are
> REALLY stable!" ([toolkit § Rustup][toolkit])

`rust-toolchain.toml` selects `nightly` (minimal profile) with `rustfmt`,
`clippy`, `rust-analyzer` and `rust-src`. Any `cargo` command in this
directory uses it, and `just setup` installs it and updates it to the
latest nightly. Nightly gives the newest clippy `nursery` lints, the
unstable rustfmt options in `rustfmt.toml` (`imports_granularity`,
`group_imports`), and compiler speedups before they reach stable.

What keeps nightly safe here:

- The code uses no `#![feature(...)]`, so it still builds on stable and
  `cargo install --git` works for users who never touch nightly. The
  `stable` CI job (`cargo +stable test`, a required check) proves that on
  every CI run.
- CI installs a fresh nightly on every run, and a weekly scheduled run
  catches a breaking nightly before a pull request does. If one breaks the
  build, pin `channel = "nightly-YYYY-MM-DD"` to the last good date until
  it is fixed upstream (CLAUDE.md § Toolchain). `renovate.json` switches
  off Renovate's `rust-toolchain` manager, which would otherwise move that
  pin forward every day.

### No `rust-version`, on purpose

`Cargo.toml` declares no `rust-version` (minimum supported Rust version,
MSRV). A declared one is more than documentation: Cargo's resolver 3, the
default in edition 2024, is MSRV-aware, so `cargo update` prefers
dependency versions whose own `rust-version` fits the declared one and
takes newer ones only when nothing older fits. In a project that builds
with the newest nightly, that would hold dependency updates back for an old
toolchain nobody here uses. What the project does promise, that the code
builds on stable, the `stable` CI job checks directly. (Edition 2024 alone
already needs Rust 1.85 or later.)

A project that publishes a library is different: its users build it with
their own toolchains. Declare `rust-version` there and check it in CI:

- Install [cargo-hack] and run
  `cargo hack check --rust-version --workspace --all-targets`. Leave out
  the `--ignore-private` that the Cargo book's example passes: it skips
  every package with `publish = false`, which this one has.
- Run only check, build and test on the old toolchain. `rustfmt.toml`'s
  nightly-only options and the newest lints in `[lints.clippy]` fail or
  warn there.
- In a job written by hand, select the old toolchain with
  `cargo +<version>` or `RUSTUP_TOOLCHAIN`: `rustup default` loses to
  `rust-toolchain.toml`.

[cargo-hack]: https://github.com/taiki-e/cargo-hack

## Task runner: just

Every developer and CI task is a recipe in the `justfile`, run by [just].
A bare `just` lists the recipes in groups (gates, code, audit, build,
release, machine).

- **One file for every platform.** On macOS, Linux and WSL a recipe runs
  in `bash -euo pipefail`; on native Windows it runs in Windows PowerShell
  (`powershell.exe`), which every Windows machine has. Most recipes are a
  single cargo or tool command that runs the same in either shell. The few
  that need real scripting have a `[unix]` and a `[windows]` variant. The
  release recipes (`release-check`, `tag`) and `check-rulesets` need bash:
  on Windows they stop with a message pointing at WSL, macOS or Linux.
- **Shared names.** The recipe names are meant to match justanotherspy's
  Go template, so that `just check`, `just ci`, `just setup` and
  `just doctor` mean the same thing in both. New recipes are added;
  existing ones are not renamed (`.claude/rules/scripts.md`).
- **A version floor.** `set minimum-version := "1.56.0"` makes an older
  just stop with a clear message instead of misreading a recipe. The setup
  scripts install a pinned, sha256-checked just 1.59.0; Ubuntu's apt
  package is too old.

Why just: it is one binary, installed at a pinned version with its
checksum, and the justfile names the shell for each platform, so a recipe
behaves the same on a stock Windows machine as on macOS or Linux rather
than depending on whatever `/bin/sh` a machine has. A recipe runs without
compiling anything first, and just needs no Rust toolchain, so
`just setup` and `just doctor` work on a machine whose toolchain is
missing or broken. Most tasks here are one command (`cargo clippy`,
`shellcheck`, `actionlint`), and several are not about Rust at all
(shellcheck, PSScriptAnalyzer, the workflow audits, the setup scripts), so
a recipe runs the command as written.

[just]: https://just.systems/man/en/

## Strict lints: learn Rust, never panic

> "These lints do two things: Teach you rust. Stop panics at runtime."
> ([Rust § Strict Lints][Rust])

`Cargo.toml`'s `[lints.clippy]` is the lint set from the source, verbatim:

- **`pedantic`** ("UM, ACTUALLY") and **`nursery`** (newer lints still
  being refined) are denied. They catch unidiomatic code: needless clones,
  missing `#[must_use]`, casts that lose information, overly long
  functions, doc comments missing `# Errors` sections. Read each error's
  explanation link: this is the "teach you Rust" half.
- **Every panic path** is denied: `unwrap_used`, `expect_used`,
  `indexing_slicing`, `arithmetic_side_effects`, `unreachable`,
  `unimplemented`, `unchecked_time_subtraction`, `todo`, `string_slice`,
  `panic_in_result_fn`, `panic`, `exit`, `as_conversions`. A program that
  passes them can still return an error, but it does not crash on a
  surprise `None`, an out-of-range index, an overflowing add or a lossy
  cast. The failure path shows up in the types instead.

This project adds `dbg_macro`, `print_stdout` and `print_stderr` (output
goes through a `&mut impl Write` so commands are testable), forbids
`unsafe_code`, and warns on `missing_docs` and `unreachable_pub`.

`just clippy` runs the whole set over every target and feature with
warnings as errors (`cargo clippy --workspace --all-targets --all-features
--locked -- -D warnings`); `just lint` adds `cargo fmt --check` and is what
the pre-commit hook runs. The release profile backs the lints up at run
time with overflow checks and `panic = "abort"`
([Release builds and platform hardening](#release-builds-and-platform-hardening)).

What to write instead of the denied forms:

| Denied | Write |
| --- | --- |
| `x.unwrap()`, `x.expect("…")` | `x?`, `x.ok_or_else(…)?`, `x.unwrap_or(…)`, `let Some(v) = x else { … }` |
| `v[i]`, `&s[a..b]` | `v.get(i)`, `s.get(a..b)`, iterators |
| `a + b` on runtime values | `a.checked_add(b)`, `saturating_add`, `wrapping_add` |
| `x as u32` | `u32::from(x)`, `u32::try_from(x)?` |
| `std::process::exit(1)` | return `ExitCode` from `main` |
| `todo!()`, `unimplemented!()` | return an error, or leave the feature out |

### Prototyping stays fast, in tests

> "If you're wondering how to prototype code quickly using `.unwrap()` and
> friends - put them in unit tests, clippy ignores those!"
> ([Rust § Strict Lints][Rust])

`clippy.toml` sets `allow-unwrap-in-tests`, `allow-expect-in-tests`,
`allow-panic-in-tests` and `allow-indexing-slicing-in-tests`, so
`#[cfg(test)]` code may panic freely: a panic is how a test fails.
Integration tests under `tests/` are separate crates, not `#[cfg(test)]`
modules, so they allow those lints with a crate-level `#![allow(…)]`
instead (see `tests/cli.rs`).

For more depth, the source recommends the video *Rust: Don't Panic* and
the article [Your Clippy Config Should Be Stricter][stricter].

[stricter]: https://emschwartz.me/your-clippy-config-should-be-stricter/

## The inner loop: rust-analyzer, bacon, the pre-commit hook

> "I recommend running `bacon clippy` in a terminal, watching the excellent
> output and following its advice. Remember, that the first error in your
> file is not always the one to fix - the first error in the COMPILER
> output usually is." ([toolkit § Bacon][toolkit])

- **rust-analyzer** ships as a toolchain component; point your editor's
  LSP at it. `.vscode/settings.json` makes it check with clippy over every
  target and feature, as `just clippy` does, and Claude Code uses it
  through `.claude/skills/rust-lsp`, with clippy as its check command too.
- **[bacon]** re-runs a job on every save and shows the first error at
  the top. `just watch` starts it (so does plain `bacon`). `bacon.toml`
  overrides its default `clippy` job to the gate `just clippy` runs (every
  target, every feature, `-D warnings`), so a green bacon screen means
  `just clippy` passes too. Its other jobs cover the rest of the loop:
  press `t` for nextest, `d` for rustdoc, `r` to run the binary (pass
  arguments with `bacon run -- greet Ferris`), `b` for the benchmarks and
  `c` to return to clippy; `bacon doctest` runs the doctests. bacon never
  exits, so it is for people at a terminal, not for scripts or agents.
  `just setup --all` installs it.
- **The pre-commit hook** (`just hooks`, see
  [below](#environment-setup-scripts-the-dev-container-devenv-and-git-hooks))
  runs `just lint` before each commit, so a red lint does not reach a
  commit even when bacon was not running.

[bacon]: https://dystroy.org/bacon/

## Tests: cargo-nextest

> "Though you can test your code with `cargo test` and doctests with
> `cargo test --doc` [...] your testing will be much more powerful and,
> almost as important, PRETTIER with nextest." ([toolkit § cargo-nextest][toolkit])

`just test` runs [nextest] (`cargo nextest run --workspace --all-features
--locked`), passing extra arguments to it: `just test greet` runs the tests
whose names match. nextest does not run doctests, so `just doctest` runs
`cargo test --doc`, and `just check` runs both. `.config/nextest.toml`
sets:

- a **slow-test** timeout (flag at 30 s, kill at 60 s), so a hang fails
  instead of stalling CI;
- `fail-fast = false`, so one failure does not hide the others;
- a **`serial` test group** with one thread: name a test `…serial…` when it
  touches shared global state (environment variables, the working
  directory) and nextest will not run it alongside another;
- a **`ci` profile** (CI sets `NEXTEST_PROFILE=ci`) that prints a failure's
  output both as it happens and in the summary.

Nextest features to reach for when you need them, all linked from the
source: [retries], [heavy tests][threads-required], [record, replay and
rerun][rerun], [coverage] and [mutation testing][mutants]
(`cargo mutants`; `mutants.out/` is already ignored in `.gitignore`).
Coverage is wired in: `just coverage` runs `cargo llvm-cov nextest`
(`just coverage --html` writes a browsable report), and the CI `coverage`
job writes a summary to the run's page. It is report-only: not a required
check, and nothing is uploaded to a third-party service.

[nextest]: https://nexte.st/
[retries]: https://nexte.st/docs/features/retries/
[threads-required]: https://nexte.st/docs/configuration/threads-required/
[rerun]: https://nexte.st/docs/features/record-replay-rerun/
[coverage]: https://nexte.st/docs/integrations/test-coverage/
[mutants]: https://nexte.st/docs/integrations/cargo-mutants/

## Benchmarks: criterion

> "`cargo bench`, like `cargo test` has a pluggable backend, and
> `criterion` provides advanced statistics and report generation."
> ([toolkit § Criterion][toolkit])

`benches/greet.rs` benchmarks the example `greeting` function with
[criterion]. Each benchmark runs many times; criterion reports a
confidence interval and whether the change since the last run is
significant. The HTML report is at `target/criterion/report/index.html`.

- `just bench` runs every benchmark, passing extra arguments to criterion:
  `just bench --save-baseline main`, then on your branch
  `just bench --baseline main` to compare.
- Wrap inputs in `std::hint::black_box` so the optimiser cannot compute
  the answer at compile time.
- Each file in `benches/` needs a `[[bench]]` entry with `harness = false`
  in `Cargo.toml`, since criterion provides its own `main`.
- `just bench` runs `cargo bench --bench '*'`, not a bare `cargo bench`:
  the bare form also runs the lib and binary targets under libtest, which
  rejects criterion's flags.

[criterion]: https://github.com/criterion-rs/criterion.rs

## Release builds and platform hardening

None of this comes from the sources. It is here because the project ships
prebuilt binaries for six targets ([docs/releasing.md](releasing.md) lists
them), and [docs/security.md](security.md) places each control in the
threat model.

### The release profile

`Cargo.toml`'s `[profile.release]`:

| Setting | Effect | Why |
| --- | --- | --- |
| `opt-level = 3`, `lto = "fat"`, `codegen-units = 1` | whole-program optimisation | a smaller, faster binary, paid for in release build time |
| `panic = "abort"` | a panic ends the process at once, without unwinding | a smaller binary; destructors do not run after a panic, so do not rely on them for cleanup that must happen. Cargo ignores the setting for tests and benchmarks, which still unwind |
| `overflow-checks = true` | integer overflow panics (and so aborts) instead of wrapping | Cargo turns overflow checks off in release builds by default. The lints ban unchecked arithmetic in this crate's code; the profile applies to every crate in the build, dependencies included |
| `strip = true` | removes the symbol table | size only: it is not a hardening measure, and backtraces from a release binary name fewer functions |

CI never builds the release profile, so the release workflow runs each
release binary's `--version` before packaging it (the x86_64 macOS
binary, cross-built on Apple silicon, gets a file-type check instead).
`.claude/rules/rust.md` forbids loosening `panic = "abort"` or
`overflow-checks` to make code pass.

### Windows: static C runtime and Control Flow Guard

`.cargo/config.toml` adds two flags to every Windows MSVC build in this
checkout, local, CI and release alike:

- `-C target-feature=+crt-static` links the C runtime statically. The MSVC
  targets link it dynamically by default, which makes a binary depend on
  the Visual C++ Redistributable being installed.
- `-C control-flow-guard` turns on Control Flow Guard, which link.exe
  leaves off by default. ASLR and DEP are already on by default. CFG covers
  this crate and its dependencies, not the prebuilt standard library.

**Never set `RUSTFLAGS`** (or `CARGO_ENCODED_RUSTFLAGS`) for this checkout,
in a workflow, a script or your shell. Cargo takes rustflags from the first
source it finds, and either environment variable replaces
`.cargo/config.toml`'s flags instead of adding to them, so a Windows build
would silently lose the static runtime and Control Flow Guard. A new flag
goes into `.cargo/config.toml`, the only place for rustflags here.

### Linux and macOS: on by default

The Rust target specifications already turn on the usual Linux hardening
for the Linux targets, glibc (`gnu`) and `musl`, on x86_64 and aarch64:
position-independent executables (static PIE for the musl builds), full
RELRO (`-z relro -z now`) and inline stack probes against stack clashes.
The macOS targets have inline stack probes too. Nothing needs setting;
`rustc +nightly -Z unstable-options --print target-spec-json --target
<triple>` shows each target's settings.

Stack smashing protection (`-Z stack-protector`) and the CFI sanitizers
are not on: they are nightly-only `-Z` flags, and a `-Z` flag in
`.cargo/config.toml` would break every stable build (`cargo install --git`
and the `stable` CI job), so they are left out.

### Static Linux release binaries

The release builds its Linux binaries for `x86_64-unknown-linux-musl` and
`aarch64-unknown-linux-musl`. The musl targets link statically by default,
so a release binary runs on any distribution, whatever its glibc version.
No dependency of the binary compiles C code, so those targets need only
`rustup target add`, not a musl C toolchain. Adding a crate that builds C
(through the `cc` crate, say) changes that: check the musl release builds
before merging it.

### cargo auditable

The release workflow builds every binary with [cargo-auditable]
(`cargo auditable build --release --locked --target <triple>`; version
0.7.8 or later, since older versions embed nothing on Windows with Rust
1.100 and later). It embeds the exact dependency list (crate names,
versions and sources, as compressed JSON in a `.dep-v0` linker section) in
the binary. With this project's starting dependencies that adds well under
a kilobyte, and it survives `strip = true`. Anyone holding the binary can
then check it against the RustSec advisory database with
`cargo audit bin <path>`, and Trivy, Grype and Syft read the same section.
Local builds
(`just build-release`) are plain `cargo build` and do not embed it.

[cargo-auditable]: https://github.com/rust-secure-code/cargo-auditable

## Dependencies: finding, adding, trimming, updating

> "Before opening your browser and heading to crates.io, or - my favourite -
> lib.rs, to find a package for this or that, try `cargo search`."
> ([toolkit § Search & Add][toolkit])

- **Find:** `cargo search <term>`, or browse [lib.rs]. The source's TUI,
  [cargo-seek], wraps search, add and install (`cargo install cargo-seek`;
  the devenv shell has it).
- **Inspect before adding:** `cargo info <crate>` shows the licence, MSRV
  and every feature flag, so you enable only what you need.
- **Add:** a new crate is the maintainer's decision; the `add-dependency`
  skill (`.claude/skills/add-dependency/SKILL.md`) walks the checks. Then
  `cargo add <crate> --features …`, and `just deny` checks the new
  dependency tree against `deny.toml` ([below](#supply-chain-cargo-deny-advisories-dependency-review-renovate)).
- **Trim:** the source's honourable mention, [cargo-shear], finds
  dependencies that `Cargo.toml` declares but no code uses. `just shear`
  runs it locally, and `just audit` (part of `just ci`, so the Linux CI
  job) fails a pull request that leaves one behind.
- **Update:** `just outdated` is the source's `cargo update -n` (dry run):
  `cargo update --dry-run --verbose` lists what `cargo update` would change
  and the newer versions it will not take. The devenv shell runs the same
  check when it opens. Renovate opens the actual update pull requests.

[lib.rs]: https://lib.rs
[cargo-seek]: https://crates.io/crates/cargo-seek
[cargo-shear]: https://github.com/Boshen/cargo-shear

## Supply chain: cargo-deny, advisories, dependency review, Renovate

None of this comes from the sources either. [cargo-deny] enforces the
policy in `deny.toml`, through `just deny`
(`cargo deny --all-features --locked check`), which is part of
`just audit` and so of `just ci` and every Linux CI run:

- **Advisories.** Every RustSec vulnerability fails the check. So does an
  unmaintained or unsound crate anywhere in the dependency graph
  (`unmaintained = "all"`, `unsound = "all"`), and a yanked version
  (`yanked = "deny"`). An advisory may be ignored only with its id, a
  reason and an expiry, so the exception comes back for review, and an
  ignore that no longer matches anything fails too
  (`unused-ignored-advisory = "deny"`).
- **Licences.** An allow-list; any licence not on it is denied. Add to it
  deliberately. `.github/workflows/dependency-review.yml` carries the same
  list: change both.
- **Bans.** A `*` version requirement is denied (`wildcards = "deny"`, set
  explicitly). Duplicate versions only warn: they cost build time and
  binary size, not safety.
- **Sources.** crates.io only: no git dependencies, no other registry.

`Cargo.lock` is committed and every build uses `--locked`, so what was
checked is what builds. Two workflows and Renovate add to the policy:

- **Daily advisories.** `.github/workflows/advisories.yml` runs
  `cargo deny check advisories` against the committed lockfile every day,
  and on a push to `main` that changes `Cargo.lock` or `deny.toml`. CI
  checks advisories only when it runs, so an advisory or a yank published
  in between would otherwise wait for the next pull request. GitHub emails
  a failed scheduled run to whoever last changed its schedule. Fix it with
  `cargo update`, or an ignore with an id, a reason and an expiry.
- **Dependency review.** `.github/workflows/dependency-review.yml` checks
  each pull request's dependency changes against GitHub's advisory
  database. A known vulnerability of any severity, in any scope (Cargo.lock
  does not mark dev-dependencies, so they can arrive as "unknown"), or a
  licence outside the list fails it. It reads GitHub's dependency graph,
  which `scripts/repo-settings.sh` turns on; a private repository also
  needs GitHub Code Security and the repository variable `CODE_SECURITY`
  set to `true`.
- **Renovate** opens the update pull requests. `renovate.json` extends the
  shared `local>justanotherspy/renovate` preset. What it does here:
  - The `rust-toolchain` manager is off: the toolchain rolls with nightly,
    a dated pin is the escape hatch from a broken one, and the manager
    would move that pin forward every day.
  - A regex manager reads the setup scripts. A
    `# renovate: datasource=crate depName=<crate>` line directly above
    `CARGO_DENY_VERSION=<version>` in `scripts/setup.sh` (or
    `$CargoDenyVersion = '<version>'` in `scripts/setup.ps1`) lets Renovate
    bump the crates.io tools those scripts build. The hash-pinned downloads
    (rustup, just, cargo-nextest, shellcheck, actionlint) carry no such
    line, because a bump needs every platform's sha256 too: those are
    bumped by hand, version and hashes together.
  - CI's tools come from `taiki-e/install-action` without version numbers,
    so the action's pin decides them, and Renovate bumps that pin (the
    commit SHA and its version comment together). The release names
    versions for its two build tools, cargo-auditable and cargo-cyclonedx;
    Renovate's github-actions manager reads those from the action's `tool`
    input and bumps them as crates.
  - A second regex manager reads TruffleHog's scanner image (the `image`
    input and a `version` of `tag@sha256:digest`) through the docker
    datasource, and a package rule groups it with the action in one pull
    request that is merged by hand (GHCR publishes no release dates, so the
    image cannot wait out a release age). That pull request opens as soon
    as a release is out and shows the wait as a pending
    `renovate/stability-days` check instead. Two more rules make every
    other new action release wait seven days before it is proposed, and
    keep an update that only moves an action's pinned tag to another commit
    for review by hand. Package rules keep the dev container's base image
    pinned by digest, leave its feature updates for review by hand, and
    give the bootstrap workflow's Ubuntu containers digest updates only.

[cargo-deny]: https://embarkstudios.github.io/cargo-deny/

## The standard library, and go-to crates

The sources list a personal standard library (crates for nearly every
project) and go-to crates (for particular kinds of project). This project
starts with only what its CLI skeleton uses. Add the others when your
project needs them, not in advance: every dependency costs compile time and
supply-chain surface, and `cargo-shear` fails CI on one that goes unused.

| Crate | Job | In this project | Source |
| --- | --- | --- | --- |
| [clap] (derive) | argument parsing | **yes**, `src/cli.rs` | toolkit § Clap |
| [color-eyre] | application errors: `Result`, `.wrap_err()`, colourful reports | **yes**, `src/main.rs` | toolkit § Color-eyre |
| [criterion] | benchmarks | **yes** (dev), `benches/` | toolkit § Criterion |
| [serde] | serialisation (with `serde_json`, `toml`) | when needed | toolkit § Serde |
| [jiff] | dates and times | when needed | toolkit § Jiff |
| [rayon] | data parallelism: `.iter()` → `.par_iter()` | when needed | toolkit § Rayon |
| [itertools] | extra iterator adaptors (`interleave`, `kmerge`, `join`, …) | when needed | toolkit § Itertools |
| [thiserror] | typed errors in a library's public API | when needed | toolkit § Color-eyre (honourable mention) |
| [command-run] | running subprocesses, with results and captured output | when needed | toolkit § Command-run |
| [reqwest] | HTTP client (rustls by default) | when needed | toolkit § Reqwest |
| [sqlx] | compile-time-checked SQL | when needed | toolkit § SQLx |
| [utoipa] | OpenAPI docs generated from types | when needed | toolkit § Utoipa |
| [leptos], [dioxus], [tauri] | web frontend; full-stack/desktop/mobile UI; native webview shell | when needed | toolkit § Leptos, Dioxus |

Some notes on these:

- **color-eyre for applications, thiserror for libraries.** An application
  mostly reports errors, so one `eyre::Report` with context is enough. A
  library's callers match on errors, so they need a typed `enum`. This
  crate is both: `src/lib.rs` is internal to the binary, so it uses eyre
  too. Split out a public library and its errors should become thiserror
  types.
- **Parse arguments into types.** "It's argparse, not argvalidate. Do it
  once, and, ideally, let clap do it for you." Parse into enums, paths and
  numbers at the edge, in `src/cli.rs`, so the logic below never
  re-validates strings.
- **Rayon before async.** "Rayon is the simplest parallelism library
  you'll ever use, try it before you reach for heavyweight async
  frameworks." For CPU-bound work, build the logic as an iterator pipeline
  and parallelise by changing `.iter()` to `.par_iter()`. Reach for an
  async runtime only for I/O concurrency.
- **jiff, not chrono.** The [Rust] page lists chrono; the 2026
  toolkit moved to jiff ("encourages you to jump into the pit of success")
  and keeps chrono as the honourable mention. This project follows the
  newer advice.

[clap]: https://docs.rs/clap
[color-eyre]: https://docs.rs/color-eyre
[serde]: https://serde.rs
[jiff]: https://docs.rs/jiff
[rayon]: https://docs.rs/rayon
[itertools]: https://docs.rs/itertools
[thiserror]: https://docs.rs/thiserror
[command-run]: https://docs.rs/command-run
[reqwest]: https://docs.rs/reqwest
[sqlx]: https://docs.rs/sqlx
[utoipa]: https://docs.rs/utoipa
[leptos]: https://leptos.dev
[dioxus]: https://dioxuslabs.com
[tauri]: https://tauri.app

## Design patterns

### Typestate: make invalid states unrepresentable

> "The typestate pattern is an API design pattern that encodes information
> about an object's run-time state in its compile-time type."
> ([Rust § Typestate Pattern][Rust])

Put the state in a type parameter and give each state its own `impl`
block. A transition consumes `self` and returns the next state, so calling
a method in the wrong state is a compile error rather than a runtime check.
It works well alongside the no-panic lints: the `unreachable!()` you might
otherwise write for "can't happen in this state" never needs to exist.

```rust
use std::marker::PhantomData;

// The states: zero-sized types that exist only at compile time.
pub struct Red;
pub struct Green;
pub struct Yellow;

// The set of valid states.
pub trait SignalState {}
impl SignalState for Red {}
impl SignalState for Green {}
impl SignalState for Yellow {}

// The state is a type parameter, not a field.
pub struct TrafficSignal<S: SignalState> {
    name: String,
    state: PhantomData<S>,
}

// Methods on every state.
impl<S: SignalState> TrafficSignal<S> {
    pub fn name(&self) -> &str {
        &self.name
    }

    // Consumes `self`, so the old state cannot be used again.
    fn transition<T: SignalState>(self) -> TrafficSignal<T> {
        TrafficSignal { name: self.name, state: PhantomData }
    }
}

// A new signal starts at red, and red can only turn green.
impl TrafficSignal<Red> {
    pub fn new(name: impl Into<String>) -> Self {
        Self { name: name.into(), state: PhantomData }
    }

    pub fn go(self) -> TrafficSignal<Green> {
        self.transition()
    }
}

impl TrafficSignal<Green> {
    pub fn slow(self) -> TrafficSignal<Yellow> {
        self.transition()
    }
}

impl TrafficSignal<Yellow> {
    pub fn stop(self) -> TrafficSignal<Red> {
        self.transition()
    }
}

fn main() {
    let signal = TrafficSignal::new("Main St").go().slow().stop();
    assert_eq!(signal.name(), "Main St");

    // TrafficSignal::new("Main St").slow();
    // error[E0599]: no method named `slow` found for struct `TrafficSignal<Red>`
}
```

Use it for builders with required steps, protocol handshakes, and
anything that is opened, used and closed. The source keeps a complete
working example at [0atman/typestate-template][typestate].

[typestate]: https://github.com/0atman/typestate-template

### Reading function signatures: bounds and `where`

> "Rust Function Signatures are complex, but they can be understood through
> thorougher thought though." ([Rust § Rust Function Signatures][Rust])

A bound inline and the same bound in a `where` clause mean the same thing:

```rust
fn walk_pet<W: Walk>(pet: &mut W) {
    pet.walk();
}

// is the same as

fn walk_pet<W>(pet: &mut W)
where
    W: Walk,
{
    pet.walk();
}
```

Keep short bounds inline. Move them to `where` when there are several, or
when they involve associated types, so the parameter list stays readable.
The source points to pretzelhammer's
[Tour of Rust's Standard Library Traits][traits] for the traits these
bounds use.

[traits]: https://github.com/pretzelhammer/rust-blog/blob/master/posts/tour-of-rusts-standard-library-traits.md

### Iterator pipelines

> "Ergonomic Rust programs are often built around data that is mutated by
> iterators in a pipeline." ([toolkit § Itertools][toolkit])

Prefer `map` / `filter` / `fold` chains to index loops. They avoid the
`indexing_slicing` lint by construction, they read as a description of the
data flow, and they are one `.par_iter()` away from running in parallel
with rayon. Note the source's own erratum: itertools' adaptors are *not*
all guaranteed zero-cost.

## Environment: setup scripts, the dev container, devenv and git hooks

**The setup scripts** are how a machine gets the toolchain and tools, and
running them again (`just setup`) is how it updates them.
`scripts/setup.sh` covers macOS, Linux, WSL, the dev container and Claude
Code on the web; `scripts/setup.ps1` covers native Windows, under Windows
PowerShell 5.1 or PowerShell 7. They install a C compiler and linker,
rustup from a pinned `rustup-init` when rustup is missing (never
`curl | sh`), the nightly from `rust-toolchain.toml` with its components,
and just and cargo-nextest as pinned release binaries. shellcheck comes
too, except on Windows, and on Linux outside cloud sessions so do
bubblewrap and socat for the Claude Code sandbox. `--all` (`-All` on
Windows) adds what `just ci` and `just coverage` use: cargo-deny,
cargo-shear, cargo-llvm-cov, bacon and zizmor, built from crates.io source
with `cargo install --locked`; actionlint as a pinned binary; and on
Windows, PSScriptAnalyzer.

Every prebuilt download is checked against a sha256 pinned in the script
before it is used (cargo checks the crates.io tools against the registry's
checksums), and a tool already at its pinned version is left alone, so the
scripts are idempotent and a second run takes seconds. `just doctor`
reports what is installed and exits 1 while a tool that `just check` or
`just ci` needs is missing (pwsh, cargo-llvm-cov and bacon are optional).
[docs/dev-station.md](dev-station.md) covers each platform.

**The dev container** (`.devcontainer/`) gives VS Code and Codespaces an
Ubuntu 24.04 image with Node and Claude Code, the image and its features
pinned by digest. Its post-create step runs `scripts/setup.sh --all`, so it
ends up with every tool `just ci` uses.

> "Look, you don't HAVE to use devenv [...] But isn't it COOL that you get
> all this in a SINGLE config file that you can check in to your project's
> repo, and share with your colleagues!?" ([toolkit § Devenv][toolkit])

**devenv.** `devenv.nix` and `devenv.yaml` are the source's [devenv]
configuration, adapted to this project: nightly Rust from
[oxalica's rust-overlay] (with `rust-toolchain.toml`'s components plus
`llvm-tools` for coverage), the tools `just setup --all` installs (taken
from nixpkgs, so at nixpkgs' versions rather than the scripts' pins), the
source's cargo-seek and cargo-generate, an update check on entering the
shell, and rustfmt and clippy git hooks. It is **optional**: the setup
scripts stay how CI, Windows and non-Nix machines get their tools, and
nothing else in the repository depends on devenv. Install devenv, then run
`devenv shell`; `just lint-powershell` skips there, since nixpkgs has no
PSScriptAnalyzer. If you do not use Nix, delete both files.

**Git hooks.** Without devenv, `just hooks` points git at `.githooks/`,
whose `pre-commit` runs `just pre-commit`: `cargo fmt --check` and the
strict clippy gate, the same as `just lint`, and the same check as the
source's `git-hooks.hooks.clippy`. It leaves out the tests so that it stays
fast enough to keep on. Pick one hook mechanism: once `core.hooksPath` is
set, git ignores the hooks devenv installs.

[devenv]: https://devenv.sh
[oxalica's rust-overlay]: https://github.com/oxalica/rust-overlay

## Editors

The source uses Neovim with [LazyVim](https://www.lazyvim.org), and names
Helix, VS Code and Zed as good alternatives, all with vim keybindings. Any
of them works here: they all speak LSP to rust-analyzer. `.editorconfig`
covers indentation and line endings for every editor, and `.vscode/`
shares the VS Code settings that make the editor agree with the gates
(rust-analyzer checking with clippy) and recommends extensions.

## Where this project differs, and why

| Source says | This project | Why |
| --- | --- | --- |
| `rustup default nightly` | `rust-toolchain.toml` picks nightly per project | A clone builds with the right toolchain without changing your global default; CI reads the same file |
| Lint set as listed | The same set, plus `dbg_macro`, `print_stdout`, `print_stderr`, `unsafe_code = "forbid"`, `missing_docs` | Output goes through a writer so it can be tested; docs are enforced |
| Standard library in every project | Only what the code uses | cargo-shear and cargo-deny keep the dependency graph honest; add crates as they are needed |
| chrono (Rust page) | jiff | The 2026 toolkit prefers jiff |
| devenv for everything | `scripts/setup.sh` and `scripts/setup.ps1` (`just setup`) and the dev container; devenv optional | Works on any host, native Windows included, and in CI and Claude Code on the web without Nix, with every download pinned and sha256-checked |
| Nextest retries available | `retries = 0` | A test that passes on retry is a bug to fix, not to hide |

<!-- TEMPLATE:START -->
The sources start a new project from a `cargo generate` template. This
project is a GitHub template repository instead: a generated repository is
renamed by the Template Cleanup workflow rather than by Liquid
placeholders, so the template itself builds and passes CI.
<!-- TEMPLATE:END -->
