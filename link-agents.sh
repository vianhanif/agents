#!/usr/bin/env bash
# Link ~/.agents/AGENTS.md into the current directory (Warp project rules).
set -euo pipefail

src="$HOME/.agents/AGENTS.md"
dst="$PWD/AGENTS.md"

if [[ ! -f "$src" ]]; then
  echo "AGENTS.md not found: $src" >&2
  exit 1
fi

if [[ -e "$dst" && ! -L "$dst" ]]; then
  echo "AGENTS.md already exists (not a symlink): $dst" >&2
  exit 1
fi

ln -sfn "$src" "$dst"
echo "linked: $dst -> $src"
