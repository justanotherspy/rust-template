# Optional Nix development environment (https://devenv.sh): `devenv shell`
# gives the tools `just setup --all` installs, from nixpkgs, isolated from
# the rest of the machine. Nothing else in the repository needs it;
# scripts/setup.sh stays the way CI and non-Nix hosts get set up.
# Adapted from https://www.namtao.com/rust-toolkit-2026/ (docs/rust-practices.md).
{ pkgs, ... }:

{
  # Nightly from oxalica's rust-overlay (the `rust-overlay` input in
  # devenv.yaml), with the components rust-toolchain.toml lists plus
  # llvm-tools for `just coverage`.
  languages.rust = {
    enable = true;
    channel = "nightly";
    components = [ "rustc" "cargo" "clippy" "rustfmt" "rust-analyzer" "rust-src" "llvm-tools" ];
  };

  # The justfile's tools. nixpkgs sets these versions, not the pins in
  # scripts/setup.sh. `just lint-powershell` skips here: it needs pwsh and
  # the PSScriptAnalyzer module, which nixpkgs does not package.
  packages = with pkgs; [
    just
    cargo-nextest
    cargo-deny
    cargo-shear
    cargo-llvm-cov
    bacon
    shellcheck
    actionlint
    zizmor
    # Nix-only extras: search crates.io, start a project from a template.
    cargo-seek
    cargo-generate
  ];

  # Show which dependencies have newer versions each time the shell opens;
  # offline, say so instead of failing the shell.
  enterShell = ''
    echo "Crates ready to update with 'cargo update' (just outdated):"
    cargo update --dry-run || echo "(offline: skipped the update check)"
  '';

  # The same gate as .githooks/pre-commit, installed by devenv. Use one or
  # the other: git ignores .git/hooks once `just hooks` sets core.hooksPath.
  git-hooks.hooks = {
    rustfmt.enable = true;
    clippy = {
      enable = true;
      settings = {
        allFeatures = true;
        denyWarnings = true;
      };
    };
  };
}
