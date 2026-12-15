# Developer tasks. `just` lists them; `just ci` is what the Linux CI job runs.
#
# The same recipes work on macOS, Linux, WSL and native Windows: most are a
# single cargo or tool command that any shell runs, and the few that need a
# real script have a [unix] (bash) and a [windows] (PowerShell) version.
# Install just and the tools with scripts/setup.sh (Windows:
# scripts\setup.ps1); `just doctor` says what is missing.
#
# Recipes that take arguments (test, coverage, bench, run, setup) hand them
# on unchanged on unix. On Windows they are pasted into the PowerShell
# command line, so an argument with spaces or parentheses needs PowerShell's
# quotes inside your shell's: just test -E "'test(greet)'".
# Reference: https://just.systems/man/en/

set minimum-version := "1.56.0"

# A bare `just` lists the recipes. (A list recipe that ran `just --list`
# would break where just is not on PATH or its path has a space in it.)
set default-list

[unix]
set shell := ["bash", "-euo", "pipefail", "-c"]

# Windows PowerShell, which every Windows machine has. The first command
# drops PowerShell 7's module directories from PSModulePath: a just started
# from pwsh passes pwsh's PSModulePath on, and powershell.exe then cannot
# load its own cmdlets, Write-Host included. It uses only operators, which
# need no module.
[windows]
set shell := ["powershell.exe", "-NoLogo", "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-Command", "$env:PSModulePath = (($env:PSModulePath -split ';') -notmatch '\\\\PowerShell\\\\|\\\\Microsoft\\.PowerShell_') -join ';';"]

# --- gates ------------------------------------------------------------------

# fmt --check, strict clippy, tests and doctests: run before every commit.
[group("gates")]
check: fmt-check clippy test doctest

# check + rustdoc, script linting and the audits: what the Linux CI job runs.
[group("gates")]
ci: check docs lint-shell lint-powershell audit

# fmt --check + strict clippy.
[group("gates")]
lint: fmt-check clippy

# Supply-chain and workflow audits: cargo-deny, cargo-shear, actionlint, zizmor.
[group("gates")]
audit: deny shear actionlint zizmor

# What the pre-commit hook runs (just hooks turns it on).
[group("gates")]
pre-commit: lint

# --- code -------------------------------------------------------------------

# Format the code.
[group("code")]
fmt:
    cargo fmt --all

# Fail if any file is not formatted.
[group("code")]
fmt-check:
    cargo fmt --all --check

# The strict lint set from Cargo.toml over every target, warnings as errors.
[group("code")]
clippy:
    cargo clippy --workspace --all-targets --all-features --locked -- -D warnings

# Tests through nextest; extra arguments go to nextest: `just test greet`.
[group("code")]
[positional-arguments]
[unix]
test *args:
    cargo nextest run --workspace --all-features --locked "$@"

# Tests through nextest; extra arguments go to nextest: `just test greet`.
[group("code")]
[windows]
test *args:
    cargo nextest run --workspace --all-features --locked {{ args }}

# Doctests (nextest does not run them).
[group("code")]
doctest:
    cargo test --doc --workspace --all-features --locked

# Build the API docs with warnings as errors.
[env("RUSTDOCFLAGS", "-D warnings")]
[group("code")]
docs:
    cargo doc --no-deps --workspace --all-features --locked

# Line coverage through cargo-llvm-cov: `just coverage --html`.
[group("code")]
[positional-arguments]
[unix]
coverage *args:
    cargo llvm-cov nextest --workspace --all-features --locked "$@"

# Line coverage through cargo-llvm-cov: `just coverage --html`.
[group("code")]
[windows]
coverage *args:
    cargo llvm-cov nextest --workspace --all-features --locked {{ args }}

# criterion benchmarks (benches/): `just bench --save-baseline main`.
[group("code")]
[positional-arguments]
[unix]
bench *args:
    cargo bench --package rust-template --bench '*' -- "$@"

# criterion benchmarks (benches/): `just bench --save-baseline main`.
[group("code")]
[windows]
bench *args:
    cargo bench --package rust-template --bench '*' -- {{ args }}

# bacon: strict clippy on every save (t tests, r run, ? keys); never exits.
[group("code")]
watch:
    bacon

# --- supply chain and workflows ---------------------------------------------

# cargo-deny: advisories, licences, bans and sources (deny.toml).
[group("audit")]
deny:
    cargo deny --all-features --locked check

# Dependencies Cargo.toml declares but the code never uses.
[group("audit")]
shear:
    cargo shear

# Dependencies with newer versions (what `cargo update` would change).
[group("audit")]
outdated:
    cargo update --dry-run --verbose

# Lint the GitHub Actions workflows (and shellcheck their run: blocks).
[group("audit")]
actionlint:
    actionlint

# Audit the GitHub Actions workflows for security problems, offline.
[group("audit")]
zizmor:
    zizmor --offline .

# shellcheck every shell script, git hooks included.
[group("audit")]
[script("bash")]
[unix]
lint-shell:
    set -euo pipefail
    shopt -s nullglob
    files=(scripts/*.sh .githooks/* .claude/hooks/*.sh .devcontainer/*.sh)
    shellcheck --external-sources "${files[@]}"

# shellcheck every shell script, git hooks included.
[group("audit")]
[windows]
lint-shell:
    Write-Host 'lint-shell: skipped on Windows (shellcheck runs on macOS, Linux, WSL and in CI)'

# PSScriptAnalyzer over scripts/*.ps1 (needs PowerShell 7 off Windows).
[group("audit")]
[script("bash")]
[unix]
lint-powershell:
    set -euo pipefail
    if ! command -v pwsh >/dev/null 2>&1; then
        if [ -n "${CI:-}" ]; then
            echo "lint-powershell: pwsh is not installed" >&2
            exit 1
        fi
        echo "lint-powershell: skipped (install PowerShell 7 to lint scripts/*.ps1)"
        exit 0
    fi
    pwsh -NoLogo -NoProfile -NonInteractive -File scripts/lint-powershell.ps1

# PSScriptAnalyzer over scripts/*.ps1 (needs PowerShell 7 off Windows).
[group("audit")]
[windows]
lint-powershell:
    & ./scripts/lint-powershell.ps1; if (-not $?) { exit 1 }; exit $LASTEXITCODE

# --- build and run ----------------------------------------------------------

# Debug build.
[group("build")]
build:
    cargo build --locked

# Optimised build into target/release/.
[group("build")]
build-release:
    cargo build --release --locked

# Run the binary: `just run greet Ferris`.
[group("build")]
[positional-arguments]
[unix]
run *args:
    cargo run --locked -- "$@"

# Run the binary: `just run greet Ferris`.
[group("build")]
[windows]
run *args:
    cargo run --locked -- {{ args }}

# cargo install into $CARGO_HOME/bin.
[group("build")]
install:
    cargo install --path . --locked

# Remove target/.
[group("build")]
clean:
    cargo clean

# --- release (maintainers; docs/releasing.md and the release skill) ----------

# Read-only checks before tagging: version, lockfile, changelog, clean main.
[arg("version", pattern='\d+\.\d+\.\d+')]
[group("release")]
[unix]
release-check version:
    scripts/release-check.sh {{ version }}

# Signed annotated tag vX.Y.Z from the changelog section; does not push it.
[arg("version", pattern='\d+\.\d+\.\d+')]
[confirm("Create a signed release tag on this commit?")]
[group("release")]
[unix]
tag version: (release-check version)
    scripts/changelog-section.sh {{ version }} | git tag -s "v{{ version }}" --cleanup=verbatim -F -
    @echo "Tagged v{{ version }}. Push it to release: git push origin v{{ version }}"

# The release recipes need bash: cut releases from macOS, Linux or WSL.
[group("release")]
[private]
[windows]
release-check version:
    Write-Error 'release-check needs bash: run it from WSL, macOS or Linux (docs/releasing.md)'; exit 1

# The release recipes need bash: cut releases from macOS, Linux or WSL.
[group("release")]
[private]
[windows]
tag version:
    Write-Error 'tag needs bash: run it from WSL, macOS or Linux (docs/releasing.md)'; exit 1

# Check that ci.yml's job names match the required checks in the rulesets.
[group("release")]
[unix]
check-rulesets:
    bash scripts/check-rulesets.sh

# check-rulesets needs bash and jq: run it from macOS, Linux or WSL.
[group("release")]
[private]
[windows]
check-rulesets:
    Write-Error 'check-rulesets needs bash: run it from WSL, macOS or Linux'; exit 1

# --- machine ----------------------------------------------------------------

# Install or update the toolchain and tools: `just setup --all` adds the CI tools.
[group("machine")]
[positional-arguments]
[unix]
setup *args:
    ./scripts/setup.sh "$@"

# Install or update the toolchain and tools: `just setup --all` adds the CI tools.
[group("machine")]
[windows]
setup *args:
    & ./scripts/setup.ps1 {{ args }}; if (-not $?) { exit 1 }; exit $LASTEXITCODE

# Run fmt --check + clippy before every commit (.githooks/pre-commit).
[group("machine")]
hooks:
    git config core.hooksPath .githooks

# Report the installed tools; exits 1 when one that check or ci needs is missing.
[group("machine")]
[script("bash")]
[unix]
doctor:
    set -uo pipefail
    # A probe must not install the toolchain rust-toolchain.toml names
    # (rustup 1.28 and later would, silently, from this directory).
    export RUSTUP_AUTO_INSTALL=0
    missing=0
    tier=required
    report() { # report <command> <needed by> <version command...>
        local cmd=$1 need=$2
        shift 2
        if command -v "$cmd" >/dev/null 2>&1; then
            printf '  ok       %-16s %s\n' "$cmd" "$("$@" 2>&1 | awk '/[0-9]+[.][0-9]+/ { print; exit }')"
        else
            printf '  missing  %-16s needed by %s\n' "$cmd" "$need"
            if [ "$tier" = required ]; then missing=$((missing + 1)); fi
        fi
    }
    echo "required for just check:"
    report just "everything" just --version
    report rustup "everything" rustup --version
    report cargo "everything" cargo --version
    report cargo-nextest "just test" cargo nextest --version
    echo "required for just ci:"
    report cargo-deny "just deny" cargo deny --version
    report cargo-shear "just shear" cargo shear --version
    report actionlint "just actionlint" actionlint -version
    report zizmor "just zizmor" zizmor --version
    report shellcheck "just lint-shell" shellcheck --version
    echo "optional:"
    tier=optional
    report pwsh "just lint-powershell (skipped without it)" pwsh --version
    report cargo-llvm-cov "just coverage" cargo llvm-cov --version
    report bacon "just watch" bacon --version
    if [ "$missing" -ne 0 ]; then
        echo "$missing required tool(s) missing: install them with scripts/setup.sh --all"
        exit 1
    fi

# Report the installed tools; exits 1 when one that check or ci needs is missing.
[group("machine")]
[windows]
doctor:
    & ./scripts/setup.ps1 -Doctor; if (-not $?) { exit 1 }; exit $LASTEXITCODE
