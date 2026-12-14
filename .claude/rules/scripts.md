---
paths:
  - "scripts/**"
  - ".githooks/**"
  - ".claude/hooks/**"
  - ".devcontainer/**"
  - "justfile"
---

# Scripts, hooks, the justfile and the dev container

These run on every dev station: macOS (Apple silicon and Intel), Linux,
WSL2, native Windows 11 (x64 and arm64, Windows PowerShell 5.1 and
PowerShell 7), the dev container, Claude Code on the web and CI.

## Bash (`*.sh`, `.githooks/*`, `.claude/hooks/*.sh`)

- `#!/usr/bin/env bash`, `set -euo pipefail` (a Claude Code hook uses
  `set -u` alone, since it must never fail), then `cd "$(dirname "$0")/.."`
  so the script works from any directory. The header comment documents
  usage; where a script takes `--help`, it prints that comment.
- Portable across GNU and BSD userlands and bash 3.2 (what macOS ships): no
  associative arrays, `mapfile`, `readlink -f`, GNU-only `sed`/`awk`/`grep`
  flags, or `sha256sum` alone (fall back to `shasum -a 256`; the macOS
  runner has no coreutils). Spell non-ASCII bytes as escapes so the file
  stays ASCII (see the em dash in `scripts/release-check.sh`).
- shellcheck clean: `just lint-shell` runs `shellcheck --external-sources`
  over `scripts/*.sh`, `.githooks/*`, `.claude/hooks/*.sh` and
  `.devcontainer/*.sh`. A script somewhere else needs adding to that list.

## PowerShell (`scripts/*.ps1`)

- **Pure ASCII.** Windows PowerShell 5.1 reads a BOM-less UTF-8 file as the
  ANSI code page, so one curly quote or dash breaks parsing.
- Runs in Windows PowerShell 5.1 and PowerShell 7. `just lint-powershell`
  (PSScriptAnalyzer 1.25.0 with `PSScriptAnalyzerSettings.psd1`) checks
  syntax, cmdlets and .NET types against 5.1, and must report nothing.
- `Set-StrictMode -Version Latest` and `$ErrorActionPreference = 'Stop'`.
- Check `$LASTEXITCODE` after **every** native command: `Stop` does not
  cover them (and `PSNativeCommandUseErrorActionPreference` stays off so
  winget's non-zero success codes are judged by the script). winget's
  -1978335135 (already installed) and -1978335189 (no update), and the VS
  installer's 3010 and 1641 (restart pending), are success.
- On 5.1: `Invoke-WebRequest -UseBasicParsing` (it can stop and prompt
  otherwise), TLS 1.2 forced on `[Net.ServicePointManager]`, and
  `$ProgressPreference = 'SilentlyContinue'` (the progress bar makes
  downloads many times slower).
- After installing something, rebuild `$env:Path` from the Machine and User
  values before looking for it. `Get-FileHash` returns uppercase hex:
  compare hashes case-insensitively.
- `Write-Host` is fine (the rule is excluded: the scripts talk to a person).

## Both setup scripts

- **Idempotent and non-interactive.** A tool already at its pinned version
  is left alone, so a second run takes seconds (the Claude Code on the web
  hook runs `scripts/setup.sh` every session). No prompts; `sudo` only when
  a system package is missing, and without a terminal only if `sudo -n true`
  succeeds (`can_root`), so a missing optional package is a warning, not a
  failed run.
- **Probe the copy the script installs.** `setup.sh` puts `$cargo_bin`
  first on PATH; `setup.ps1` probes through `Resolve-Tool`, since Windows
  puts Machine PATH entries before User ones. Both warn at the end when
  PATH finds another copy of an installed tool first.
- On Windows a running `.exe` can be renamed but not overwritten:
  `Install-Prebuilt` moves the old copy aside and the next run deletes it,
  so `just setup` can replace the `just.exe` it runs from.
- **Every download is pinned and sha256-checked** before it runs. Never
  `curl | sh` or `irm | iex`: rustup comes from the pinned `rustup-init`
  with its hash. Prefer the release's published checksum; record the hash
  of the asset as downloaded only when there is none (ShellCheck).
- **Version pins sit in variables at the top**, the same versions in
  `setup.sh` and `setup.ps1`. A crate built from source with
  `cargo install --locked --version X` carries this comment line directly
  above its variable, the same text in both scripts, which the regex
  manager in `renovate.json` reads:

  ```sh
  # renovate: datasource=crate depName=cargo-deny
  CARGO_DENY_VERSION=0.22.3
  ```

  ```powershell
  # renovate: datasource=crate depName=cargo-deny
  $CargoDenyVersion = '0.22.3'
  ```

  Hash-pinned downloads (rustup, just, cargo-nextest, shellcheck,
  actionlint, and in `setup.ps1` the PSScriptAnalyzer Gallery package,
  unpacked without NuGet or `Install-Module`) get **no** renovate comment:
  bump the version and every one of its hashes together, by hand, verified
  against the release (PSScriptAnalyzer together with `ci.yml`'s copy).
- Never set `RUSTFLAGS`: it replaces `.cargo/config.toml`'s rustflags (the
  static CRT and Control Flow Guard on Windows).

## The justfile

- Every recipe works in both shells the justfile sets: bash on unix
  (`bash -euo pipefail -c`) and Windows PowerShell on Windows
  (`powershell.exe -NoLogo -NoProfile -NonInteractive -ExecutionPolicy
  Bypass -Command`). A single cargo or tool command runs in either; anything
  with shell syntax gets a `[unix]` and a `[windows]` variant (`[unix]`
  ones that need a real script use `[script("bash")]`).
- The Windows shell's first command drops PowerShell 7's directories from
  `PSModulePath`. A just started from pwsh hands pwsh's `PSModulePath` to
  powershell.exe, which then cannot load its own cmdlets. Keep that command
  free of cmdlets; the `windows (nightly)` CI job runs just from pwsh, which
  keeps it tested.
- A `[windows]` recipe that runs a script ends with
  `; if (-not $?) { exit 1 }; exit $LASTEXITCODE`. With
  `; exit $LASTEXITCODE` alone, a failure before the script's own `exit`
  (an unknown argument, a module that does not load, an exception) leaves
  `$LASTEXITCODE` unset, and the recipe passes.
- A recipe that takes arguments (`*args`) has a `[unix]` variant with
  `[positional-arguments]` and `"$@"`, so every argument reaches the
  command as given, and a `[windows]` variant with `{{ args }}`
  (`powershell.exe -Command` joins its arguments into one line, so
  positional arguments cannot help there; the justfile's header says how to
  quote).
- Every recipe exists on both: a unix-only one (`release-check`, `tag`,
  `check-rulesets`) gets a `[private]` `[windows]` stub that says where to
  run it and exits 1.
- Recipe names are shared with the Go template: add, do not rename. Keep
  `set minimum-version` (1.56.0) in step with the just features the recipes
  use; the setup scripts install 1.59.0, and Ubuntu's apt `just` is too old.
- There is no Makefile and no `cargo xtask`: never refer to either.

## Hooks

- A Claude Code hook (`.claude/hooks/`) never fails a session: every path
  exits 0, and its stdout goes into Claude's context, so it prints one line
  and sends logs to `target/`. It acts only where it should (the
  SessionStart hook exits at once unless `CLAUDE_CODE_REMOTE=true`). It is
  run as `bash <path>`, so it needs no exec bit, and on Windows it runs in
  Git Bash.
- `.githooks/pre-commit` (opt in with `just hooks`) only execs
  `just pre-commit`; Git for Windows runs it with its bundled bash.

## The dev container (`.devcontainer/`)

- The base image and every feature are pinned by digest, with the version
  in a comment above. Renovate refreshes the image digest; features pinned
  by digest are bumped by hand (`docs/dev-station.md` says how).
- Claude Code's login survives a rebuild only with both the volume at
  `/home/vscode/.claude` and `CLAUDE_CONFIG_DIR` pointing at it.
- No `NET_ADMIN` egress firewall (`docs/dev-station.md` says why).
  `post-create.sh` runs `scripts/setup.sh --all`, so keep that path working
  inside the container.
