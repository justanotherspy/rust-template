#!/usr/bin/env bash
# Package one target's release binary the way the release workflow ships it
# (docs/releasing.md): <name>-<target>.tar.gz (or .zip for Windows) holding
# the binary, LICENSE and README.md at the top level, and beside it
# <name>-<target>.sha256 in sha256sum's format ("<hex>  <archive>"), which
# `sha256sum -c` and `shasum -a 256 -c` both read.
#
#   scripts/package-release.sh x86_64-unknown-linux-musl dist
#
# The binary must already be built at target/<target>/release/ (the workflow
# runs `cargo auditable build --release --locked --target <target>` first).
# The name comes from Cargo.toml. Runs on the release runners' shells: bash
# on Linux and macOS, Git Bash on Windows (where the zip is made by 7-Zip,
# which the Windows runner images ship; `zip` is the fallback elsewhere).
set -euo pipefail
cd "$(dirname "$0")/.."

target="${1:-}"
out="${2:-}"
if [ -z "$target" ] || [ -z "$out" ] || [ "$#" -ne 2 ]; then
  echo "usage: scripts/package-release.sh <target> <out-dir>" >&2
  exit 2
fi

name="$(sed -n 's/^name = "\(.*\)"$/\1/p' Cargo.toml | head -n 1)"
# The name becomes file names and archive members: keep it to what a crate
# name may hold, so nothing below needs quoting beyond the usual.
case "$name" in
  "" | *[!A-Za-z0-9_-]*) echo "package-release: bad package name '$name' in Cargo.toml" >&2; exit 1 ;;
esac

case "$target" in
  *-windows-*) bin="$name.exe" archive="$name-$target.zip" ;;
  *) bin="$name" archive="$name-$target.tar.gz" ;;
esac
built="target/$target/release/$bin"
if [ ! -f "$built" ]; then
  echo "package-release: $built is missing; build it with cargo auditable build --release --locked --target $target" >&2
  exit 1
fi

mkdir -p "$out"
out="$(cd "$out" && pwd)"
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
cp "$built" LICENSE README.md "$stage/"
rm -f "$out/$archive"

case "$archive" in
  *.zip)
    if command -v 7z > /dev/null; then
      (cd "$stage" && 7z a -tzip -bd "$out/$archive" "$bin" LICENSE README.md > /dev/null)
    elif command -v zip > /dev/null; then
      (cd "$stage" && zip -q -X "$out/$archive" "$bin" LICENSE README.md)
    else
      echo "package-release: neither 7z nor zip is installed" >&2
      exit 1
    fi
    ;;
  *)
    # COPYFILE_DISABLE keeps macOS tar from adding ._* metadata files.
    COPYFILE_DISABLE=1 tar -czf "$out/$archive" -C "$stage" "$bin" LICENSE README.md
    ;;
esac

# The checksum line is written by hand: Git Bash's sha256sum marks files
# binary ("<hex> *<file>"), and the asset format is the two-space form.
if command -v sha256sum > /dev/null; then
  digest="$(sha256sum "$out/$archive")"
else
  digest="$(shasum -a 256 "$out/$archive")"
fi
digest="${digest%% *}"
case "$digest" in
  *[!0-9a-f]* | "") echo "package-release: bad sha256 for $archive: '$digest'" >&2; exit 1 ;;
esac
if [ "${#digest}" -ne 64 ]; then
  echo "package-release: bad sha256 for $archive: '$digest'" >&2
  exit 1
fi
printf '%s  %s\n' "$digest" "$archive" > "$out/$name-$target.sha256"
printf '%s\n' "$out/$archive" "$out/$name-$target.sha256"
