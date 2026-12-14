#!/usr/bin/env bash
# Render the Homebrew cask for one released version on stdout: download the
# four archives the cask installs (macOS on Apple silicon and Intel, the
# static musl builds for Linux on arm64 and x86_64) with their published
# .sha256 files, check each archive against its file, and fill the
# placeholders of .github/homebrew/cask.rb.tmpl. The release workflow pushes
# the result to justanotherspy/homebrew-tap as Casks/<name>.rb
# (docs/releasing.md).
#
#   scripts/render-cask.sh 0.3.0 > cask.rb
#   scripts/render-cask.sh v0.3.0     the same (a leading v is dropped)
#
# The cask's name, binary and description come from Cargo.toml's `name` and
# `description`; the repository from GITHUB_REPOSITORY, else the `origin`
# remote. Every archive must already be on the published release: a missing
# one fails the script, and so does a digest that disagrees with its .sha256
# file. RENDER_CASK_BASE_URL replaces the download location (any URL curl
# reads, file:// included) to try the script against local files.
# Portable shell only (shasum, not sha256sum: the macOS runner has no
# coreutils).
set -euo pipefail
cd "$(dirname "$0")/.."

version="${1:-}"
if [ -z "$version" ]; then
  echo "usage: scripts/render-cask.sh <version>" >&2
  exit 2
fi
version="${version#v}"
semver='^[0-9]+\.[0-9]+\.[0-9]+$'
if ! [[ "$version" =~ $semver ]]; then
  echo "render-cask: '$version' is not a version of the form X.Y.Z" >&2
  exit 2
fi

# The first `key = "value"` in Cargo.toml, which is [package]'s.
package_field() {
  sed -n "s/^$1 = \"\\(.*\\)\"\$/\\1/p" Cargo.toml | head -n 1
}
name="$(package_field name)"
desc="$(package_field description)"
repo="${GITHUB_REPOSITORY:-$(git remote get-url origin | sed -E 's#^.*github\.com[:/]##; s#\.git$##')}"
if [ -z "$name" ] || [ -z "$desc" ] || [ -z "$repo" ]; then
  echo "render-cask: need name and description in Cargo.toml and a GitHub repository (got '$name', '$desc', '$repo')" >&2
  exit 1
fi
# Both land unescaped in sed replacements and Ruby strings below.
case "$name" in
  *[!A-Za-z0-9_-]*) echo "render-cask: bad package name '$name'" >&2; exit 1 ;;
esac
case "$repo" in
  */*/* | */ | /* | *[!A-Za-z0-9_./-]*) echo "render-cask: bad repository '$repo'" >&2; exit 1 ;;
  */*) ;;
  *) echo "render-cask: bad repository '$repo' (want owner/name)" >&2; exit 1 ;;
esac
base="${RENDER_CASK_BASE_URL:-https://github.com/$repo/releases/download/v$version}"
template=".github/homebrew/cask.rb.tmpl"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# Downloads one target's archive and .sha256, checks the one against the
# other, and prints the digest. `--retry` covers transient errors only; a
# 404 (asset not attached) fails at once.
sha() {
  local archive="$name-$1.tar.gz" sums="$name-$1.sha256" file digest
  for file in "$archive" "$sums"; do
    curl -fsSL --retry 5 -o "$tmp/$file" "$base/$file" || {
      echo "render-cask: cannot download $base/$file" >&2
      return 1
    }
  done
  # The .sha256 file must name exactly this archive, in sha256sum's format.
  digest="$(sed -n "s/^\\([0-9a-f]\\{64\\}\\)  $archive\$/\\1/p" "$tmp/$sums")"
  if [ -z "$digest" ] || [ "$(wc -l < "$tmp/$sums" | tr -d ' ')" != 1 ]; then
    echo "render-cask: $sums is not one '<sha256>  $archive' line" >&2
    return 1
  fi
  if ! (cd "$tmp" && shasum -a 256 -c "$sums" > /dev/null); then
    echo "render-cask: $archive does not match $sums" >&2
    return 1
  fi
  printf '%s\n' "$digest"
}

# Escapes a value for the replacement side of a sed `s|...|...|`, and for the
# Ruby double-quoted string it lands in.
escape() {
  printf '%s' "$1" | sed -e 's/[\\"#]/\\&/g' -e 's/[|&\\]/\\&/g'
}

# Plain assignments, one per line: `set -e` stops on a failed command
# substitution here, where it would not inside sed's argument list.
sha_x86_64_apple_darwin="$(sha x86_64-apple-darwin)"
sha_aarch64_apple_darwin="$(sha aarch64-apple-darwin)"
sha_x86_64_linux="$(sha x86_64-unknown-linux-musl)"
sha_aarch64_linux="$(sha aarch64-unknown-linux-musl)"
desc_escaped="$(escape "$desc")"

rendered="$(sed \
  -e "s|@@VERSION@@|$version|g" \
  -e "s|@@NAME@@|$name|g" \
  -e "s|@@REPO@@|$repo|g" \
  -e "s|@@DESC@@|$desc_escaped|g" \
  -e "s|@@SHA_X86_64_APPLE_DARWIN@@|$sha_x86_64_apple_darwin|" \
  -e "s|@@SHA_AARCH64_APPLE_DARWIN@@|$sha_aarch64_apple_darwin|" \
  -e "s|@@SHA_X86_64_LINUX@@|$sha_x86_64_linux|" \
  -e "s|@@SHA_AARCH64_LINUX@@|$sha_aarch64_linux|" \
  "$template")"

# A placeholder the template added but this script does not know would
# otherwise reach the tap as literal text. A here-string, not a pipe: under
# pipefail, `grep -q` exiting early can fail the writer (SC2337).
if grep -q '@@' <<< "$rendered"; then
  echo "render-cask: unreplaced placeholder in $template:" >&2
  grep '@@' <<< "$rendered" >&2
  exit 1
fi
printf '%s\n' "$rendered"
