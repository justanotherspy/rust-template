#!/usr/bin/env bash
# postCreateCommand for .devcontainer/devcontainer.json: runs once, as the
# container's user, when the container is created.
set -euo pipefail
cd "$(dirname "$0")/.."

# Docker creates a named volume at a path the image lacks as root-owned, and
# Claude Code keeps its login and settings there.
claude_dir="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
if [ -d "$claude_dir" ] && [ ! -w "$claude_dir" ]; then
  sudo chown "$(id -u):$(id -g)" "$claude_dir"
fi

scripts/setup.sh --all
