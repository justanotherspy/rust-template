#!/usr/bin/env bash
# Install or update the Rust toolchain and the tools the justfile recipes use,
# on macOS, Linux, WSL, a dev container or Claude Code on the web. Native
# Windows has its own script: scripts/setup.ps1.
#
#   scripts/setup.sh             system packages (C compiler and linker,
#                                pkg-config, curl, git, xz, unzip; on Linux
#                                also bubblewrap and socat for the Claude Code
#                                sandbox), rustup, the nightly toolchain from
#                                rust-toolchain.toml (updated, with its
#                                components), just, cargo-nextest, shellcheck
#   scripts/setup.sh --all       + what `just ci` and `just coverage` add:
#                                cargo-deny, cargo-shear, cargo-llvm-cov (and
#                                the llvm-tools component), bacon, zizmor,
#                                actionlint
#   scripts/setup.sh --binstall  with --all: take those cargo tools prebuilt
#                                through an installed cargo-binstall instead
#                                of compiling them from crates.io source
#   scripts/setup.sh --help      this text
#
# Idempotent and non-interactive: a tool already at its pinned version is
# left alone, so a second run takes seconds (the Claude Code on the web
# SessionStart hook runs this on every session). As root it needs no sudo;
# otherwise sudo runs only when a system package is missing, and without a
# terminal only if it needs no password. Every prebuilt download is pinned
# and sha256-checked. It also creates the parts of ~/.cargo that the Claude
# Code sandbox lets commands write. docs/dev-station.md has the details.
set -euo pipefail
cd "$(dirname "$0")/.."

# --- pins -------------------------------------------------------------------
# Hash-pinned downloads: bump a version and all of its hashes in
# pinned_sha256 together, by hand (Renovate leaves these alone). Each hash is
# the release's published checksum where it has one, else the sha256 of the
# asset as downloaded when the pin was set.
RUSTUP_VERSION=1.29.3
JUST_VERSION=1.59.0
NEXTEST_VERSION=0.9.152
SHELLCHECK_VERSION=0.12.0
ACTIONLINT_VERSION=1.7.12

# --all builds these from crates.io source with `cargo install --locked`,
# which checks every crate against the registry checksum. Renovate bumps them
# (the same versions as scripts/setup.ps1).
# renovate: datasource=crate depName=cargo-deny
CARGO_DENY_VERSION=0.22.3
# renovate: datasource=crate depName=cargo-shear
CARGO_SHEAR_VERSION=1.14.1
# renovate: datasource=crate depName=cargo-llvm-cov
CARGO_LLVM_COV_VERSION=0.9.4
# renovate: datasource=crate depName=bacon
BACON_VERSION=3.27.0
# renovate: datasource=crate depName=zizmor
ZIZMOR_VERSION=1.33.1

# pinned_sha256 <tool>:<os>-<arch>: the sha256 of that pinned download.
pinned_sha256() {
  case "$1" in
    rustup:linux-x86_64) echo b1c8cb14e30889e7e2999e6b69e62d9e9b9ffc0f4df8180564d306d9680e6c55 ;;
    rustup:linux-aarch64) echo 9f608c142e0e38a78957d0661ba1dfaf0b6fb37184cfaa4b9a0aa57af6184282 ;;
    rustup:darwin-x86_64) echo bc107f1fb0228de7fa32413c89c1b305cea9cd256e94b01150cd054128145429 ;;
    rustup:darwin-aarch64) echo 63752a1919a3a4793173ec70f8f212621a7ce38ba6a246095984482f4de20f9f ;;
    just:linux-x86_64) echo 409044617b6f06517c1035e55ca38c8c856ff8b650e41bc2aa1ef82d5903a23e ;;
    just:linux-aarch64) echo 23871b1702bfd550fb5f901778fd4290ecf2ee034a45a889fbe96d89b188086d ;;
    just:darwin-x86_64) echo 036ead9df9bc31dbae9934ae3b4236ed124d0bafcffd33439460ae084d5c9cb7 ;;
    just:darwin-aarch64) echo 6574cea774ed4cae12e24b6aa11857de33e80dab4667cf628fd5840df96a2a9d ;;
    cargo-nextest:linux-x86_64) echo d039b43c3e0958441b6ad0a39c8884d018b3d2e8fb9928f209074b1100b5e17a ;;
    cargo-nextest:linux-aarch64) echo ca1f81a5b86533eb45ab97e0064aa88e925e53aab9a698ca6331a7cad1f85f07 ;;
    # One universal binary serves both Mac architectures.
    cargo-nextest:darwin-*) echo 2fadf57df4243e691f088ee3bff4f4ab9af16da0c95a1db84b5cb1685e098a76 ;;
    # ShellCheck publishes no checksums: these are the assets as downloaded.
    shellcheck:linux-x86_64) echo 28827970d4166f58329182a0593f506ea54b40e34f18414ff43392baff9dc754 ;;
    shellcheck:linux-aarch64) echo ce1d8583a588c1065afc6808ee2d80746d463228323281e625300b3c5df35491 ;;
    shellcheck:darwin-x86_64) echo 31b90f7479ff233e612e5a30b8120bd16194bc7453e9dfdbec40328ad791850a ;;
    shellcheck:darwin-aarch64) echo 4ea9ce683eb2a3350fb87940161b0c2c15e5d98dff3f410860401c9c9664c11a ;;
    actionlint:linux-x86_64) echo 8aca8db96f1b94770f1b0d72b6dddcb1ebb8123cb3712530b08cc387b349a3d8 ;;
    actionlint:linux-aarch64) echo 325e971b6ba9bfa504672e29be93c24981eeb1c07576d730e9f7c8805afff0c6 ;;
    actionlint:darwin-x86_64) echo 5b44c3bc2255115c9b69e30efc0fecdf498fdb63c5d58e17084fd5f16324c644 ;;
    actionlint:darwin-aarch64) echo aba9ced2dee8d27fecca3dc7feb1a7f9a52caefa1eb46f3271ea66b6e0e6953f ;;
    *) return 1 ;;
  esac
}

# --- arguments --------------------------------------------------------------
want_all=0
use_binstall=0
for arg in "$@"; do
  case "$arg" in
    --all) want_all=1 ;;
    --binstall) use_binstall=1 ;;
    -h | --help)
      awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "$0"
      exit 0
      ;;
    *)
      echo "setup: unknown argument $arg (see --help)" >&2
      exit 2
      ;;
  esac
done

# --- helpers ----------------------------------------------------------------
if [ -t 1 ]; then
  bold=$'\033[1m'
  reset=$'\033[0m'
else
  bold=""
  reset=""
fi
step() { printf '%s== %s%s\n' "$bold" "$*" "$reset"; }
note() { printf '  %-9s %s\n' "$1" "$2"; }
warn() { printf 'setup: warning: %s\n' "$*" >&2; }
die() {
  printf 'setup: %s\n' "$*" >&2
  exit 1
}
have() { command -v "$1" >/dev/null 2>&1; }

# version_of <command...>: the first X.Y.Z the command prints, or nothing.
version_of() { "$@" 2>/dev/null | grep -Eo '[0-9]+\.[0-9]+\.[0-9]+' | head -n 1 || true; }

sha256_of() {
  if have sha256sum; then
    sha256sum "$1" | awk '{ print $1 }'
  else
    shasum -a 256 "$1" | awk '{ print $1 }'
  fi
}

# Runs a command as root: directly when we are root, else through sudo
# (without a terminal, sudo -n fails instead of waiting for a password).
as_root() {
  if [ "$(id -u)" = 0 ]; then
    "$@"
  elif [ -t 0 ]; then
    sudo "$@"
  else
    sudo -n "$@"
  fi
}
# True when as_root can run without a prompt it cannot answer: as root, with
# sudo at a terminal, or without one when sudo needs no password.
can_root() {
  [ "$(id -u)" = 0 ] && return 0
  have sudo || return 1
  [ -t 0 ] && return 0
  sudo -n true 2>/dev/null
}

tmp_root="$(mktemp -d "${TMPDIR:-/tmp}/setup.XXXXXX")"
trap 'rm -rf "$tmp_root"' EXIT

# download_verified <pin key> <url>: fetch <url> into a fresh temp dir and
# print the file's path; stop if its sha256 is not the pinned one.
download_verified() {
  local want got dir file
  want="$(pinned_sha256 "$1")" || die "no pinned sha256 for $1"
  dir="$(mktemp -d "$tmp_root/dl.XXXXXX")"
  file="$dir/${2##*/}"
  curl --proto '=https' --tlsv1.2 -fsSL --retry 3 --retry-delay 2 \
    --connect-timeout 20 --max-time 600 -o "$file" "$2" || die "download failed: $2"
  got="$(sha256_of "$file")"
  if [ "$got" != "$want" ]; then
    die "$2 has sha256 $got, expected $want; refusing to use it"
  fi
  printf '%s\n' "$file"
}

# install_prebuilt <tool> <url> <member>: download the pinned archive at <url>,
# check it, and install <member> (a path inside it) as $cargo_bin/<tool>.
install_prebuilt() {
  local archive dir
  archive="$(download_verified "$1:$platform" "$2")"
  dir="$(dirname "$archive")"
  case "$archive" in
    *.tar.gz) tar -xzf "$archive" -C "$dir" ;;
    *.tar.xz) tar -xJf "$archive" -C "$dir" ;;
    *) die "unknown archive type: $archive" ;;
  esac
  mkdir -p "$cargo_bin"
  install -m 0755 "$dir/$3" "$cargo_bin/$1"
  installed="$installed $1"
  installed_bins="$installed_bins $1"
}

# cargo_install <crate> <version>: build it from crates.io source, or with
# --binstall take the prebuilt binary cargo-binstall finds for it.
cargo_install() {
  if [ "$use_binstall" = 1 ] && have cargo-binstall; then
    cargo binstall --no-confirm --locked "$1@$2"
  else
    cargo install --locked --version "$2" "$1"
  fi
  installed="$installed $1"
  installed_bins="$installed_bins $1"
}

# outdated <tool> <version> <version command...>: true (and says so) when the
# tool is missing or at another version; false when it is already pinned.
outdated() {
  local tool=$1 want=$2 got
  shift 2
  got="$(version_of "$@")"
  if [ "$got" = "$want" ]; then
    note ok "$tool $want"
    return 1
  fi
  note install "$tool $want${got:+ (replacing $got)}"
}

# --- where are we -----------------------------------------------------------
case "$(uname -s)" in
  Linux) os=linux ;;
  Darwin) os=darwin ;;
  MINGW* | MSYS* | CYGWIN*) die "this is Git Bash on Windows: run scripts\\setup.ps1 from PowerShell instead (docs/dev-station.md)" ;;
  *) die "unsupported OS $(uname -s): macOS, Linux and WSL use this script, Windows uses scripts/setup.ps1" ;;
esac
case "$(uname -m)" in
  x86_64 | amd64) arch=x86_64 ;;
  aarch64 | arm64) arch=aarch64 ;;
  *) arch="$(uname -m)" ;;
esac
# A shell under Rosetta reports x86_64 on an Apple silicon Mac; the native
# arm64 binaries are the right ones there.
if [ "$os" = darwin ] && [ "$(sysctl -in sysctl.proc_translated 2>/dev/null)" = 1 ]; then
  arch=aarch64
  warn "this terminal runs under Rosetta; a native arm64 terminal is faster for everything else"
fi
platform="$os-$arch"
case "$os" in
  linux) rust_target="$arch-unknown-linux-gnu" ;;
  darwin) rust_target="$arch-apple-darwin" ;;
esac
cargo_bin="${CARGO_HOME:-$HOME/.cargo}/bin"
orig_path="$PATH"
export PATH="$cargo_bin:$PATH"
# Everything this run installed, for the summary; and the subset that are
# binaries in $cargo_bin, for the PATH shadowing check.
installed=""
installed_bins=""

remote=0
if [ "${CLAUDE_CODE_REMOTE:-}" = true ]; then remote=1; fi
in_container=0
if [ -f /.dockerenv ] || [ -f /run/.containerenv ] || [ -n "${REMOTE_CONTAINERS:-}" ] || [ -n "${CODESPACES:-}" ]; then
  in_container=1
fi
wsl=""
if [ "$os" = linux ] && [ -r /proc/sys/kernel/osrelease ]; then
  case "$(cat /proc/sys/kernel/osrelease)" in
    *WSL2* | *microsoft*) wsl=2 ;;
    *Microsoft*) wsl=1 ;;
  esac
fi

if [ "$os" = darwin ]; then
  host="macOS $(sw_vers -productVersion 2>/dev/null || echo '?')"
else
  host="$( (. /etc/os-release 2>/dev/null && echo "${PRETTY_NAME:-Linux}") || echo Linux)"
fi
if [ -n "$wsl" ]; then host="$host, WSL$wsl"; fi
if [ "$in_container" = 1 ]; then host="$host, container"; fi
if [ "$remote" = 1 ]; then host="$host, Claude Code on the web"; fi
step "setup: $host ($arch)"

if [ "$wsl" = 1 ]; then
  warn "WSL1 has no Claude Code sandbox and slow file IO: convert it with 'wsl --set-version <distro> 2' (docs/dev-station.md)"
fi
if [ -n "$wsl" ]; then
  case "$PWD" in
    /mnt/*) warn "this checkout is on the Windows drive ($PWD), which WSL reaches over 9P: builds and git are many times slower and file watching is unreliable. Clone it into the Linux filesystem (~/src/...) instead." ;;
  esac
fi

# --- system packages --------------------------------------------------------
if [ "$os" = darwin ]; then
  # rustc links with the Xcode Command Line Tools (clang, ld); they also bring
  # git. Asking xcode-select never opens the install dialog by itself.
  devdir="$(xcode-select -p 2>/dev/null || true)"
  if [ -z "$devdir" ] || { [ ! -x "$devdir/usr/bin/clang" ] && [ ! -x "$devdir/Toolchains/XcodeDefault.xctoolchain/usr/bin/clang" ]; }; then
    die "the Xcode Command Line Tools are missing. Run 'xcode-select --install', finish the dialog it opens, then re-run this script (a full Xcode works too)."
  fi
  note ok "Xcode Command Line Tools ($devdir)"
else
  pm=""
  if have apt-get; then pm=apt; elif have dnf; then pm=dnf; fi
  need=""
  want=""
  # pkg <list> <apt name> <dnf name>
  pkg() {
    local name=$2
    if [ "$pm" = dnf ]; then name=$3; fi
    case "$1" in
      need) case " $need " in *" $name "*) ;; *) need="$need $name" ;; esac ;;
      want) want="$want $name" ;;
    esac
  }
  have cc || pkg need build-essential gcc
  have make || pkg need build-essential make
  have pkg-config || pkg need pkg-config pkgconf-pkg-config
  have curl || pkg need curl curl
  have git || pkg need git git
  have xz || pkg need xz-utils xz
  have unzip || pkg need unzip unzip
  if [ ! -f /etc/ssl/certs/ca-certificates.crt ] && [ ! -f /etc/pki/tls/certs/ca-bundle.crt ]; then
    pkg need ca-certificates ca-certificates
  fi
  # The Claude Code sandbox runs commands under bubblewrap and proxies their
  # network through socat. Claude Code on the web does not use it, and a
  # fresh cloud session should not pay for apt.
  if [ "$remote" = 0 ]; then
    have bwrap || pkg want bubblewrap bubblewrap
    have socat || pkg want socat socat
  fi

  if [ -n "$need$want" ] && { [ -z "$pm" ] || ! can_root; }; then
    if [ -n "$need" ]; then
      die "missing system packages:$need. Install them with your package manager (as root) and re-run."
    fi
    warn "missing$want for the Claude Code sandbox; install them as root to use it"
    want=""
  fi
  if [ -n "$need$want" ]; then
    note install "system packages:$need$want ($pm)"
    # Word splitting is the point: package names have no spaces.
    # shellcheck disable=SC2086
    case "$pm" in
      apt)
        # Waits for a lock held by unattended-upgrades on a freshly booted VM.
        as_root env DEBIAN_FRONTEND=noninteractive apt-get -o DPkg::Lock::Timeout=120 update -qq
        as_root env DEBIAN_FRONTEND=noninteractive apt-get -o DPkg::Lock::Timeout=120 -o Dpkg::Use-Pty=0 \
          install -y -qq --no-install-recommends $need $want >/dev/null
        ;;
      dnf) as_root dnf install -y -q $need $want ;;
    esac
    installed="$installed$need$want"
  else
    note ok "system packages"
  fi
fi

# --- rustup -----------------------------------------------------------------
if ! have rustup; then
  pinned_sha256 "rustup:$platform" >/dev/null || die "no pinned rustup-init for $platform: install rustup from https://rustup.rs and re-run"
  note install "rustup $RUSTUP_VERSION"
  init="$(download_verified "rustup:$platform" "https://static.rust-lang.org/rustup/archive/$RUSTUP_VERSION/$rust_target/rustup-init")"
  chmod +x "$init"
  # It adds $CARGO_HOME/bin to the shell profile, which a dev machine wants.
  # Its stdout is a PATH how-to (the summary covers that) plus stray cc-rs
  # build output that rustup-init 1.29.3 prints; errors go to stderr.
  "$init" -y --quiet --default-toolchain none --profile minimal >/dev/null
  installed="$installed rustup"
  installed_bins="$installed_bins rustup"
fi
# `rustup toolchain install` reads rust-toolchain.toml from rustup 1.28 on.
# RUSTUP_AUTO_INSTALL=0: otherwise `rustup --version` silently installs the
# toolchain rust-toolchain.toml names, to report its rustc version.
rustup_version="$(version_of env RUSTUP_AUTO_INSTALL=0 rustup --version)"
case "$rustup_version" in
  0.* | 1.[0-9].* | 1.1[0-9].* | 1.2[0-7].*)
    note update "rustup $rustup_version (1.28 or newer is needed)"
    rustup self update || die "update rustup (rustup self update, or your package manager) and re-run"
    ;;
  *) note ok "rustup $rustup_version" ;;
esac

# The Claude Code sandbox (.claude/settings.json) lets commands write only
# these parts of ~/.cargo: the registry and git caches, cargo-deny's
# advisory databases, and cargo's lock and cache files. On Linux bubblewrap
# can only open up paths that exist, so create the missing ones (an empty
# .global-cache is a valid new database to cargo).
sandbox_cargo="$HOME/.cargo"
mkdir -p "$sandbox_cargo/registry" "$sandbox_cargo/git" "$sandbox_cargo/advisory-dbs"
for name in .package-cache .package-cache-mutate .global-cache; do
  [ -e "$sandbox_cargo/$name" ] || : >"$sandbox_cargo/$name"
done

# --- toolchain: rust-toolchain.toml, then the latest nightly ----------------
channel="$(sed -n 's/^channel *= *"\([^"]*\)".*/\1/p' rust-toolchain.toml)"
[ -n "$channel" ] || die "rust-toolchain.toml names no channel"
# `rustup toolchain install` installs the channel with the components and
# profile the file lists (and adds a component the file gained since);
# `rustup update` then moves it to the newest build, components included.
if grep -q "^$channel-$rust_target" <<<"$(rustup toolchain list 2>/dev/null)"; then
  if ! out="$(rustup toolchain install --no-self-update 2>&1)"; then
    printf '%s\n' "$out" >&2
    die "rustup toolchain install failed"
  fi
else
  note install "$channel toolchain (rust-toolchain.toml; a few minutes the first time)"
  rustup toolchain install --no-self-update
  installed="$installed $channel"
fi
if ! out="$(rustup update --no-self-update "$channel" 2>&1)"; then
  printf '%s\n' "$out" >&2
  die "rustup update $channel failed"
fi
# rustup's own summary, "<toolchain> unchanged - rustc ..." or "... updated -
# rustc ... (from rustc ...)", without the toolchain name.
summary="$(sed -nE "s/^ *$channel-$rust_target (unchanged|updated|installed) - //p" <<<"$out")"
case "$out" in
  *"$channel-$rust_target updated"*) note update "$channel: ${summary:-updated}" ;;
  *) note ok "$channel: ${summary:-up to date}" ;;
esac

# rustup's cargo and rustc proxies are not always next to rustup: rustup-init
# puts them in $CARGO_HOME/bin, Homebrew's keg-only rustup keeps them in its
# own prefix. Find them for this run and say so at the end.
proxy_dir=""
if ! have cargo || ! have rustc; then
  for dir in "$cargo_bin" "$(brew --prefix rustup 2>/dev/null || echo /nonexistent)/bin"; do
    if [ -x "$dir/cargo" ] && [ -x "$dir/rustc" ]; then
      proxy_dir="$dir"
      break
    fi
  done
  [ -n "$proxy_dir" ] || die "rustup installed $channel, but no cargo/rustc proxies are on PATH; see https://rust-lang.github.io/rustup/installation/already-installed-rust.html"
  export PATH="$proxy_dir:$PATH"
fi

# --- tools for `just check` -------------------------------------------------
step "tools"
if outdated just "$JUST_VERSION" just --version; then
  case "$os" in
    linux) just_target="$arch-unknown-linux-musl" ;;
    darwin) just_target="$arch-apple-darwin" ;;
  esac
  if pinned_sha256 "just:$platform" >/dev/null; then
    install_prebuilt just "https://github.com/casey/just/releases/download/$JUST_VERSION/just-$JUST_VERSION-$just_target.tar.gz" just
  else
    cargo_install just "$JUST_VERSION"
  fi
fi

if outdated cargo-nextest "$NEXTEST_VERSION" cargo-nextest nextest --version; then
  case "$platform" in
    darwin-*) nextest_target=universal-apple-darwin ;;
    *) nextest_target="$arch-unknown-linux-gnu" ;;
  esac
  if pinned_sha256 "cargo-nextest:$platform" >/dev/null; then
    install_prebuilt cargo-nextest "https://github.com/nextest-rs/nextest/releases/download/cargo-nextest-$NEXTEST_VERSION/cargo-nextest-$NEXTEST_VERSION-$nextest_target.tar.gz" cargo-nextest
  else
    cargo_install cargo-nextest "$NEXTEST_VERSION"
  fi
fi

if outdated shellcheck "$SHELLCHECK_VERSION" shellcheck --version; then
  if pinned_sha256 "shellcheck:$platform" >/dev/null; then
    install_prebuilt shellcheck "https://github.com/koalaman/shellcheck/releases/download/v$SHELLCHECK_VERSION/shellcheck-v$SHELLCHECK_VERSION.$os.$arch.tar.xz" "shellcheck-v$SHELLCHECK_VERSION/shellcheck"
  else
    warn "no pinned shellcheck for $platform: install shellcheck with your package manager for just lint-shell"
  fi
fi

# --- tools for `just ci` and `just coverage` --------------------------------
if [ "$want_all" = 1 ]; then
  if grep -q '^llvm-tools' <<<"$(rustup component list --installed 2>/dev/null)"; then
    note ok "llvm-tools (rustup component)"
  else
    note install "llvm-tools (rustup component)"
    rustup component add llvm-tools
    installed="$installed llvm-tools"
  fi
  if outdated cargo-deny "$CARGO_DENY_VERSION" cargo-deny --version; then
    cargo_install cargo-deny "$CARGO_DENY_VERSION"
  fi
  if outdated cargo-shear "$CARGO_SHEAR_VERSION" cargo-shear --version; then
    cargo_install cargo-shear "$CARGO_SHEAR_VERSION"
  fi
  if outdated cargo-llvm-cov "$CARGO_LLVM_COV_VERSION" cargo-llvm-cov llvm-cov --version; then
    cargo_install cargo-llvm-cov "$CARGO_LLVM_COV_VERSION"
  fi
  if outdated bacon "$BACON_VERSION" bacon --version; then
    cargo_install bacon "$BACON_VERSION"
  fi
  if outdated zizmor "$ZIZMOR_VERSION" zizmor --version; then
    cargo_install zizmor "$ZIZMOR_VERSION"
  fi
  if outdated actionlint "$ACTIONLINT_VERSION" actionlint -version; then
    case "$arch" in
      x86_64) al_arch=amd64 ;;
      *) al_arch=arm64 ;;
    esac
    if pinned_sha256 "actionlint:$platform" >/dev/null; then
      install_prebuilt actionlint "https://github.com/rhysd/actionlint/releases/download/v$ACTIONLINT_VERSION/actionlint_${ACTIONLINT_VERSION}_${os}_$al_arch.tar.gz" actionlint
    else
      warn "no pinned actionlint for $platform: see https://github.com/rhysd/actionlint for just actionlint"
    fi
  fi
fi

# --- the Claude Code sandbox ------------------------------------------------
# On a Linux desktop, Ubuntu's AppArmor user-namespace restriction can stop
# bubblewrap; Claude Code then runs commands unsandboxed. Containers, CI and
# cloud sessions are left out: they have their own isolation.
if [ "$os" = linux ] && [ "$remote" = 0 ] && [ "$in_container" = 0 ] && [ -z "${CI:-}" ] && have bwrap; then
  if ! bwrap --ro-bind / / true >/dev/null 2>&1; then
    warn "bubblewrap cannot start here, so the Claude Code sandbox will not run; see 'The Claude Code sandbox' in docs/dev-station.md"
  fi
fi

# --- summary ----------------------------------------------------------------
step "ready: $(rustc --version)"
note installed "${installed:- nothing: every tool was at its pinned version}"
for tool in $installed_bins; do
  # A subshell, so the PATH assignment also clears bash's command hash.
  found="$(PATH="$orig_path"; command -v "$tool" || true)"
  if [ -n "$found" ] && [ "$found" != "$cargo_bin/$tool" ]; then
    warn "your PATH finds $found before $cargo_bin/$tool; move $cargo_bin earlier to use the pinned $tool"
  fi
done

# A shell, job step or Claude Code session started before rustup was on PATH
# will not find cargo until it is: hand the directory on where we can.
bin_dir="${proxy_dir:-$cargo_bin}"
case ":$orig_path:" in
  *":$bin_dir:"*) ;;
  *)
    if [ -n "${GITHUB_PATH:-}" ]; then echo "$bin_dir" >>"$GITHUB_PATH"; fi
    if [ -n "${CLAUDE_ENV_FILE:-}" ]; then printf 'export PATH="%s:%s"\n' "$bin_dir" "\$PATH" >>"$CLAUDE_ENV_FILE"; fi
    note PATH "$bin_dir is not on this shell's PATH: open a new terminal, or run: export PATH=\"$bin_dir:\$PATH\""
    ;;
esac
echo "Next: just doctor (what is installed), just check (the pre-commit gate), just hooks (run it on every commit)."
