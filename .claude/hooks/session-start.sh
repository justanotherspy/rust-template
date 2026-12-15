#!/usr/bin/env bash
# Claude Code SessionStart hook (wired in .claude/settings.json for startup
# and resume).
#
# On a personal machine, a dev container or native Windows this does nothing:
# the tools are the user's business (just setup). In a Claude Code on the web
# session (CLAUDE_CODE_REMOTE=true) the VM starts from a fresh clone, so it
# runs scripts/setup.sh, which installs the nightly from rust-toolchain.toml,
# just, cargo-nextest and shellcheck, and puts the cargo bin directory on the
# session's PATH through CLAUDE_ENV_FILE. A second run takes seconds.
#
# Whatever it prints goes into Claude's context, so the setup log goes to
# target/ and the hook prints one line. It never fails: a hook error must not
# cost a session.
set -u

if [ "${CLAUDE_CODE_REMOTE:-}" != true ]; then
  exit 0
fi

root="${CLAUDE_PROJECT_DIR:-$(cd "$(dirname "$0")/../.." && pwd)}"
cd "$root" || exit 0

log=target/session-setup.log
mkdir -p target 2>/dev/null || log=/dev/null
if bash scripts/setup.sh >"$log" 2>&1; then
  cargo_bin="${CARGO_HOME:-$HOME/.cargo}/bin"
  rustc_version="$(PATH="$cargo_bin:$PATH" rustc --version 2>/dev/null || echo "rustc not found")"
  echo "Rust toolchain ready ($rustc_version), with just, cargo-nextest and shellcheck at their pinned versions (scripts/setup.sh; log: $log)."
else
  echo "scripts/setup.sh failed in this session (log: $log); run bash scripts/setup.sh to see why and retry."
fi
exit 0
