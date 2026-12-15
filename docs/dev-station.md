# Setting up a machine

One command sets up a machine to work on this repository, and running it again
is how you update it:

| where | command |
|---|---|
| macOS, Linux, WSL | `scripts/setup.sh` (later: `just setup`) |
| native Windows | `powershell -ExecutionPolicy Bypass -File scripts\setup.ps1` (later: `just setup`) |
| devcontainer, Codespaces | runs on its own when the container is created |
| Claude Code on the web | runs on its own at the start of each session |
| Nix | `devenv shell` |

Then `just doctor` lists what is installed and which recipes need what is
missing (it exits 1 while a tool that `just check` or `just ci` needs is
missing, so after the base install it points you at `--all`), `just check`
runs the pre-commit gate, and `just hooks` makes git run it on every
commit.

Both scripts are idempotent and never ask questions. A tool already at its
pinned version is left alone, so a second run takes a second or two. A
download that fails its checksum stops the script rather than install.

## What gets installed

The default run installs what `just check` needs. `--all` (`-All` on Windows)
adds what `just ci` and `just coverage` use.

| tool | version | how | checked by |
|---|---|---|---|
| C compiler and linker | system | Xcode Command Line Tools, apt or dnf, VS Build Tools | the package manager |
| rustup | 1.29.3 | `rustup-init` from static.rust-lang.org, only when rustup is missing | sha256 pinned in the script |
| Rust | `rust-toolchain.toml` | `rustup toolchain install`, then `rustup update` to the newest nightly | rustup |
| just | 1.59.0 | release binary | sha256 pinned in the script |
| cargo-nextest | 0.9.152 | release binary | sha256 pinned in the script |
| shellcheck | 0.12.0 | release binary (not on Windows) | sha256 pinned in the script |
| actionlint | 1.7.12 (`--all`) | release binary | sha256 pinned in the script |
| cargo-deny 0.22.3, cargo-shear 1.14.1, cargo-llvm-cov 0.9.4 (+ `llvm-tools`), bacon 3.27.0, zizmor 1.33.1 | `--all` | `cargo install --locked` from crates.io source | cargo, against the index's checksums |
| PSScriptAnalyzer | 1.25.0 (`-All`, Windows) | the PowerShell Gallery package, unpacked into Windows PowerShell's user module directory | sha256 pinned in the script |

Release binaries go into `$CARGO_HOME/bin` (`~/.cargo/bin`) next to cargo, so
one PATH entry covers everything. A pin is a version plus one sha256 per
platform: the release's published checksum where it has one (rustup, just,
cargo-nextest, actionlint), else the hash of the asset as downloaded when the
pin was set (shellcheck, which publishes none, and the PSScriptAnalyzer
package). The crates.io versions carry a
`# renovate: datasource=crate` comment and Renovate bumps them; the hashed pins
are bumped by hand, version and every hash together.

On macOS and Linux, `scripts/setup.sh --all --binstall` takes the crates.io
tools prebuilt through a `cargo-binstall` you have already installed, instead
of compiling them (about ten minutes on a fresh machine).

## macOS

```sh
xcode-select --install   # once: the C compiler and linker
scripts/setup.sh
```

The script stops with that instruction when the Command Line Tools are
missing; a full Xcode also works. Homebrew is not needed. If rustup came from
Homebrew (`brew install rustup`), its cargo and rustc proxies live in the
formula's own prefix rather than `~/.cargo/bin`; the script finds them and
says which directory to put on PATH.

Run it from a native terminal on Apple silicon. Under Rosetta it still
installs arm64 tools and warns you.

The Claude Code sandbox uses macOS's own Seatbelt, so there is nothing to
install for it.

## Linux

```sh
scripts/setup.sh
```

On Ubuntu (24.04, 26.04), Debian and Fedora the script installs the system
packages it needs with apt or dnf: a C toolchain (build-essential, or gcc
and make on Fedora), pkg-config, curl, CA certificates, git, xz and unzip, plus bubblewrap and socat for the Claude
Code sandbox. It runs as root without sudo, or calls sudo only when a package
is missing. Without a terminal (a hook, a container build) it uses sudo only
if sudo needs no password; otherwise it stops on a missing required package,
and warns and goes on when only bubblewrap or socat is missing. On another
distribution, install those yourself and run it again.

### The Claude Code sandbox

Claude Code's sandbox runs commands inside bubblewrap (`bwrap`), with socat
relaying its network proxy. It needs unprivileged user namespaces, and Ubuntu
24.04 and later restrict those through AppArmor
(`kernel.apparmor_restrict_unprivileged_userns=1`). When `bwrap` cannot start,
`scripts/setup.sh` warns. The narrow fix is an AppArmor profile that lets
`bwrap` alone create namespaces:

```sh
sudo tee /etc/apparmor.d/bwrap >/dev/null <<'EOF'
abi <abi/4.0>,
include <tunables/global>

profile bwrap /usr/bin/bwrap flags=(unconfined) {
  userns,

  include if exists <local/bwrap>
}
EOF
sudo systemctl reload apparmor
```

The blunt one, which lifts the restriction for every program, is
`sudo sysctl -w kernel.apparmor_restrict_unprivileged_userns=0`. More in
[the sandbox troubleshooting docs](https://code.claude.com/docs/en/sandbox-troubleshooting.md).

The sandbox lets commands write only some of `~/.cargo`: the `registry`,
`git` and `advisory-dbs` directories and cargo's `.package-cache`,
`.package-cache-mutate` and `.global-cache` files (`.claude/settings.json`).
bubblewrap can only open up paths that exist, so `scripts/setup.sh` creates
any that are missing, on every platform.

## WSL

WSL2 gives Windows a real Linux kernel, which makes it the closest Windows
gets to the Linux setup above, sandbox included. In PowerShell:

```powershell
wsl --install                     # Ubuntu 26.04
wsl --install -d Ubuntu-24.04     # or 24.04
```

Then, inside Ubuntu, follow [Linux](#linux). What differs:

- **Keep the repository in the Linux filesystem** (`~/src/...`), not under
  `/mnt/c`. Windows drives are reached over 9P: builds and git are many times
  slower there, and file watching (bacon, rust-analyzer) misses changes.
  `scripts/setup.sh` warns when the checkout is under `/mnt/`.
- **WSL1 is not enough.** It has no sandbox support and slow file IO; convert
  a distribution with `wsl --set-version <distro> 2`.
- **systemd** is on by default in current Ubuntu images (`[boot] systemd=true`
  in `/etc/wsl.conf`); the AppArmor fix above needs it.
- **Git credentials**: use the Git Credential Manager that Git for Windows
  installs, so WSL and Windows share one login:
  ```sh
  git config --global credential.helper "/mnt/c/Program\ Files/Git/ucrt64/bin/git-credential-manager.exe"
  ```
  The directory is `clangarm64\bin` on arm64 and `mingw64\bin` in older x64
  releases of Git for Windows; use the one that exists.
- **VS Code**: install the WSL extension (`ms-vscode-remote.remote-wsl`) on
  the Windows side and run `code .` from the checkout in WSL. The editor then
  runs its server, rust-analyzer included, inside Linux.

## Native Windows

```powershell
powershell -ExecutionPolicy Bypass -File scripts\setup.ps1          # just check
powershell -ExecutionPolicy Bypass -File scripts\setup.ps1 -All     # + just ci
powershell -ExecutionPolicy Bypass -File scripts\setup.ps1 -Doctor  # what is there
```

Windows 11 on x64 or arm64, in Windows PowerShell 5.1 or PowerShell 7.
`-ExecutionPolicy Bypass` applies to that one process, so nothing changes
machine-wide; the justfile runs its Windows recipes the same way. Once `just`
is installed, `just setup --all` (or `-All`) and `just doctor` do the same.
`just setup` can replace the `just.exe` it runs from: Windows will not
overwrite a running program, so the script moves the old copy aside and the
next run deletes it.

Recipes that take arguments (`just test`, `run`, `bench`, `coverage`,
`setup`) paste them into a PowerShell command line on Windows, so an argument
with spaces or parentheses needs PowerShell's quotes inside your shell's:
`just test -E "'test(greet)'"`. On macOS, Linux and WSL they reach the
command unchanged.

The script installs:

- **Git for Windows** (`winget install Git.Git`) when git is missing. It
  brings Git Bash, which Claude Code's Bash tool, the project's hooks and the
  git hooks run in. If Claude Code cannot find it, set
  `CLAUDE_CODE_GIT_BASH_PATH` to `C:\Program Files\Git\bin\bash.exe`.
- **Visual Studio Build Tools** with the C++ workload, when no MSVC toolset is
  found: rustc links with it, and `rustup-init` never installs it. Installing
  needs an elevated shell. Without one the script prints the exact
  `winget install Microsoft.VisualStudio.BuildTools ...` command to run as
  administrator, then you run the script again. If Build Tools are installed
  without the C++ workload, winget cannot add it: open Visual Studio
  Installer, Modify, and tick "Desktop development with C++" (and the ARM64
  build tools on arm64). The Build Tools come under the Visual Studio licence
  terms; read them for a commercial project.
- **rustup, the nightly, just and cargo-nextest**, as in the table above.
- `git config --global core.longpaths true`, because deep `target\` trees
  pass Windows' 260-character limit. Tools that are not long-path aware still
  fail there; turning on `LongPathsEnabled` (Group Policy, or the
  `HKLM\SYSTEM\CurrentControlSet\Control\FileSystem` registry value, as
  administrator) covers those too.

`-All` adds the crates.io tools, actionlint and PSScriptAnalyzer (for
`just lint-powershell`, installed into Windows PowerShell because that is the
shell `just` runs recipes in, from the pinned Gallery package with no NuGet
provider or `Install-Module`). `just lint-shell` skips on Windows; shellcheck
runs in CI, WSL and the devcontainer.

**Line endings.** `.gitattributes` checks every text file out with LF, so
Git for Windows' `core.autocrlf=true` default changes nothing here. The script
prints your current value as a reminder.

**The sandbox.** Claude Code has no sandbox on native Windows. Use WSL2 for
work that wants one.

### Dev Drive

Rust builds write many small files, and Microsoft Defender's real-time scan
slows that down. A [Dev Drive](https://learn.microsoft.com/windows/dev-drive/)
(Windows 11 22621.2338 or later, ReFS, 50 GB or more) that Windows trusts
runs Defender in performance mode, scanning without blocking the build. Put the checkouts and
the cargo home there, before the first setup run:

```powershell
setx /M CARGO_HOME D:\packages\cargo   # as administrator; then open a new terminal
```

Do not add Defender exclusions for the repository or the cargo home instead:
an excluded directory is one where downloaded crates and build scripts are
never scanned at all.

## devcontainer and Codespaces

`.devcontainer/devcontainer.json` works with VS Code's Dev Containers
extension ("Reopen in Container"), GitHub Codespaces and the `devcontainer`
CLI, on any host with Docker.

- **Image**: `mcr.microsoft.com/devcontainers/base:3-noble` (Ubuntu 24.04,
  a `vscode` user with sudo), pinned by digest.
- **Features**: Node 26 (the Node feature, 2.1.2), then Claude Code (the
  Claude Code feature, 1.0.5), both pinned by digest. The Claude Code feature
  pins only its install script: it installs the newest CLI, which then keeps
  itself updated.
- **Claude Code's login survives a rebuild**: a named volume is mounted at
  `/home/vscode/.claude` and `CLAUDE_CONFIG_DIR` points there. Both are needed;
  with the volume alone, Claude Code keeps part of its state outside it. The
  volume is per container (`claude-code-config-<id>`); remove it with
  `docker volume rm` to log out for good.
- **`.devcontainer/post-create.sh`** runs once when the container is created:
  it gives the volume to the `vscode` user (Docker creates it root-owned),
  then runs `scripts/setup.sh --all`. The first creation takes about ten
  minutes, mostly compiling the crates.io tools. Codespaces prebuilds do not
  run `postCreateCommand`; to bake the tools into a prebuild, move the command
  to `onCreateCommand`.
- **Extensions**: rust-analyzer, Even Better TOML, CodeLLDB, Claude Code,
  EditorConfig, just syntax, ShellCheck and GitHub Actions.

**Why there is no firewall.** Anthropic's reference container adds an
iptables egress allowlist (`init-firewall.sh`, with `NET_ADMIN` and `NET_RAW`)
for running Claude Code with `--dangerously-skip-permissions`. This one does
not, because the allowlist costs more than it gives here: it needs extra
capabilities on the container, it fetches `api.github.com/meta` at every start
and fails closed when that is rate limited, it covers IPv4 only, it resolves
each allowed host once, and it still allows SSH anywhere and the whole host
subnet. This repository would also have to keep crates.io, static.rust-lang.org
and the release download hosts on it. For unattended runs, use the
[reference container](https://github.com/anthropics/claude-code/tree/main/.devcontainer)
or Claude Code on the web, whose network policy is enforced outside the
session.

**The sandbox inside a container.** bubblewrap usually cannot create its
namespaces inside Docker. Claude Code's `sandbox.enableWeakerNestedSandbox`
setting (in your `.claude/settings.local.json`) lets it run there, with weaker
isolation; the container is the stronger boundary either way.

**Bumping the pins.** Renovate refreshes the base image's digest. It does not
update a feature that is pinned by digest alone, so do those by hand: get the
digest for the tag you want with
`devcontainer features info manifest ghcr.io/devcontainers/features/node:2`
(the "Canonical Identifier" line), replace it in `devcontainer.json`, and
update the version in the comment above it.

## Claude Code on the web

Nothing to do. The SessionStart hook (`.claude/hooks/session-start.sh`) runs
`scripts/setup.sh` at the start of each cloud session. The cloud image already
has rustup and a C toolchain; the script adds whatever of the nightly from
`rust-toolchain.toml`, just, cargo-nextest and shellcheck is missing or at
another version, and takes a second or two when nothing is. When the cargo
bin directory is not on the session's PATH,
the script writes it to `$CLAUDE_ENV_FILE`, so the Bash tool finds the tools
in every later command.

Cloud sessions skip bubblewrap and socat: they do not use the local sandbox,
and a fresh session should not wait for apt. For `just ci`, run
`just setup --all` in the session (about ten minutes, compiling).

If the environment uses a custom network allowlist, the script needs
`static.rust-lang.org`, `github.com`, `objects.githubusercontent.com`,
`release-assets.githubusercontent.com`, `index.crates.io` and
`static.crates.io`.

## Nix (devenv)

`devenv.nix` and `devenv.yaml` describe the same tools for
[devenv](https://devenv.sh): `devenv shell` gives the nightly from
rust-overlay (with `rust-toolchain.toml`'s components plus `llvm-tools`) and
the justfile's tools from nixpkgs, isolated from the rest of the machine.
Versions come from nixpkgs, not the pins above; `devenv update` moves them.
`just lint-powershell` skips there, since nixpkgs has no PSScriptAnalyzer.
The shell also installs a rustfmt and clippy git hook; use it or `just hooks`,
not both. Nothing else in the repository needs Nix.

## Troubleshooting

**`just: command not found` right after setup.** The cargo bin directory was
added to your PATH for new shells. Open a new terminal, or run the `export`
line (Windows: open a new terminal) the script printed.

**"your PATH finds ... before ~/.cargo/bin".** Another copy of a tool, from a
package manager, comes first on PATH and is a different version. Remove it,
or move `~/.cargo/bin` earlier.

**A download fails or a checksum does not match.** Behind a proxy, set
`HTTPS_PROXY`; with a TLS-inspecting proxy, point `SSL_CERT_FILE` (curl) and
`CARGO_HTTP_CAINFO` (cargo) at its CA bundle. Never turn verification off. A
mismatch that persists means the asset changed upstream: do not change the
hash without finding out why.

**A new nightly breaks the build.** Pin `channel = "nightly-YYYY-MM-DD"` in
`rust-toolchain.toml` to the last good date and run setup again; unpin once it
is fixed upstream.

**`bwrap` cannot start, or Claude Code says the sandbox is unavailable.** On
Ubuntu, see [The Claude Code sandbox](#the-claude-code-sandbox). In WSL, check
that the distribution is WSL2 (`wsl -l -v`).

**Builds in WSL are slow.** The checkout is probably under `/mnt/c`; clone it
into the Linux filesystem.

**Windows: "running scripts is disabled on this system".** Run the script
through `powershell -ExecutionPolicy Bypass -File ...` as shown above.

**Windows: `link.exe` not found, or `cannot find ... .lib`.** The MSVC
toolset or Windows SDK is missing: `scripts\setup.ps1 -Doctor` shows the
`msvc` row, and Visual Studio Installer's Modify adds the C++ workload.

**Windows: `winget` is not recognized.** It comes with App Installer from the
Microsoft Store; install that, or install Git and the Build Tools by hand,
then run the script again.

**Windows: Build Tools asked for a restart.** The script says so at the end.
Restart before building.

**devcontainer: Claude Code asks you to log in after a rebuild.** The volume
was removed or renamed, or `CLAUDE_CONFIG_DIR` is not set in the container:
check `echo $CLAUDE_CONFIG_DIR` and `docker volume ls`.
