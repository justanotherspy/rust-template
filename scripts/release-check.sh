#!/usr/bin/env bash
# Read-only checks to run before tagging release X.Y.Z (docs/releasing.md):
# the same conditions the release workflow's verify job enforces after the
# push, caught here while they are still cheap to fix. `just release-check
# X.Y.Z` runs it, and so does `just tag X.Y.Z` before it creates the tag.
#
#   scripts/release-check.sh 0.3.0
#   scripts/release-check.sh v0.3.0      the same (a leading v is dropped)
#
# Checks, in order, stopping at the first failure (exit 1):
#   - the argument is a semantic version X.Y.Z
#   - Cargo.toml's package version is X.Y.Z, and Cargo.lock agrees
#   - CHANGELOG.md has a "## X.Y.Z" heading with a date, a non-empty body,
#     and no "## Unreleased" section left over
#   - the current branch is main, the working tree is clean, and HEAD is
#     origin/main (after a fetch, the one thing this script changes:
#     remote-tracking refs, never the working tree)
#   - tag vX.Y.Z exists neither here nor on origin
#
# Portable bash (3.2, as macOS ships it) with POSIX grep, sed and awk.
set -euo pipefail
cd "$(dirname "$0")/.."

fail() {
  echo "release-check: $*" >&2
  exit 1
}
ok() {
  printf '  ok  %s\n' "$*"
}

version="${1:-}"
if [ -z "$version" ] || [ "$#" -gt 1 ]; then
  echo "usage: scripts/release-check.sh <X.Y.Z>" >&2
  exit 2
fi
version="${version#v}"
tag="v$version"

# Semver core without leading zeros, which Cargo refuses too.
semver='^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$'
[[ "$version" =~ $semver ]] || fail "'$version' is not a version of the form X.Y.Z"
ok "version $version"

# The first `key = "value"` line in Cargo.toml, which is [package]'s.
package_field() {
  sed -n "s/^$1 = \"\\(.*\\)\"\$/\\1/p" Cargo.toml | head -n 1
}
name="$(package_field name)"
crate="$(package_field version)"
[ -n "$name" ] || fail "no package name in Cargo.toml"
[ "$crate" = "$version" ] ||
  fail "Cargo.toml says version \"$crate\"; the release PR bumps it to $version"
ok "Cargo.toml version $crate"

# Cargo.lock records each package as a `name = ...` line followed by its
# `version = ...` line. The release builds with --locked, so a lock left at
# the old version fails every build job.
lock="$(awk -v want="name = \"$name\"" '
  $0 == want { getline; sub(/^version = "/, ""); sub(/"$/, ""); print; exit }
' Cargo.lock)"
[ "$lock" = "$version" ] ||
  fail "Cargo.lock records $name ${lock:-(missing)}, not $version; commit the lock that the build rewrote"
ok "Cargo.lock $name $lock"

# The heading is `## X.Y.Z`, an em dash, then the date (scripts/
# changelog-section.sh). The dash is spelled as its UTF-8 bytes so this file
# stays ASCII; LC_ALL=C makes grep compare bytes.
dash="$(printf '\342\200\224')"
if LC_ALL=C grep -q '^## Unreleased' CHANGELOG.md; then
  fail "CHANGELOG.md still has a \"## Unreleased\" section; the release PR renames it to \"## $version $dash YYYY-MM-DD\""
fi
escaped="$(printf '%s' "$version" | sed 's/\./\\./g')"
LC_ALL=C grep -Eq "^## $escaped $dash [0-9]{4}-[0-9]{2}-[0-9]{2}" CHANGELOG.md ||
  fail "CHANGELOG.md has no \"## $version $dash YYYY-MM-DD\" heading"
body="$(scripts/changelog-section.sh --body "$version")"
[ -n "$body" ] || fail "the CHANGELOG.md section for $version is empty; it becomes the release notes"
ok "CHANGELOG.md section $version"

branch="$(git symbolic-ref --quiet --short HEAD || true)"
[ "$branch" = main ] || fail "on ${branch:-a detached HEAD}, not main; releases are tagged on main (git switch main && git pull)"
ok "branch main"

[ -z "$(git status --porcelain)" ] ||
  fail "the working tree has uncommitted or untracked changes; the tag must name exactly what was tested (git status)"
ok "working tree clean"

git fetch --quiet origin main || fail "git fetch origin main failed"
head="$(git rev-parse HEAD)"
upstream="$(git rev-parse refs/remotes/origin/main)"
[ "$head" = "$upstream" ] ||
  fail "HEAD ($head) is not origin/main ($upstream); merge the release PR, then git pull"
ok "HEAD is origin/main ($head)"

if git rev-parse --quiet --verify "refs/tags/$tag" > /dev/null; then
  fail "tag $tag already exists here; a release tag is never moved (release a new version instead)"
fi
remote_tag=0
git ls-remote --exit-code --tags origin "refs/tags/$tag" > /dev/null || remote_tag=$?
case "$remote_tag" in
  0) fail "tag $tag already exists on origin; a release tag is never moved (release a new version instead)" ;;
  2) ;;
  *) fail "git ls-remote origin failed (exit $remote_tag)" ;;
esac
ok "tag $tag is free"

echo "release-check: $name $version is ready to tag (just tag $version)"
