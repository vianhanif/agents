#!/usr/bin/env bash
# install.sh — install this repo into ~/.agents and wire it up.
# Idempotent: safe to re-run. Never creates or sources .env.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TARGET="$HOME/.agents"

# --- 1. Move repo into ~/.agents (if not already there) ---
if [ "$REPO_DIR" != "$TARGET" ]; then
  if [ -L "$TARGET" ]; then
    rm "$TARGET"
  elif [ -e "$TARGET" ]; then
    mv "$TARGET" "${TARGET}.bak.$(date +%s)"
  fi
  mv "$REPO_DIR" "$TARGET"
  echo "Moved repo to $TARGET"
else
  echo "Repo already at $TARGET"
fi

# --- 2. Fail loudly if required sources are missing ---
for req in "$TARGET/AGENTS.md" "$TARGET/env.template" "$TARGET/skills"; do
  if [ ! -e "$req" ]; then
    echo "ERROR: required source missing: $req" >&2
    exit 1
  fi
done

# --- 3. Do NOT auto-seed .env with placeholder secrets ---
# OpenCode resolves {env:VAR} from the PROCESS environment, not from .env.
# Hosts/containers inject ROUTER9_* there. .env is optional, for standalone
# runs only: seeding it with template placeholders risks overriding real env
# if it is ever sourced. So we never auto-create or auto-source it.
if [ ! -f "$TARGET/.env" ]; then
  echo "Note: $TARGET/.env not created — env vars are expected from the host/container."
  echo "      For standalone runs: cp env.template .env, fill real values, then source it explicitly."
fi

# --- 4. Symlink AGENTS.md and agents/ into ~/.config/opencode if that dir exists ---
OPENCODE_DIR="$HOME/.config/opencode"
if [ -d "$OPENCODE_DIR" ]; then
  dst="$OPENCODE_DIR/AGENTS.md"
  if [ -e "$dst" ] && [ ! -L "$dst" ]; then
    mv "$dst" "${dst}.bak.$(date +%s)"
  fi
  ln -sfn "$TARGET/AGENTS.md" "$dst"
  echo "Linked $dst -> $TARGET/AGENTS.md"

  dst="$OPENCODE_DIR/agents"
  if [ -d "$dst" ] && [ ! -L "$dst" ]; then
    mv "$dst" "${dst}.bak.$(date +%s)"
  fi
  ln -sfn "$TARGET/agents" "$dst"
  echo "Linked $dst -> $TARGET/agents"
else
  echo "Note: $OPENCODE_DIR not found; skipping AGENTS.md and agents symlinks."
fi

# --- 5. Fix detached HEAD if a default branch exists ---
if [ -d "$TARGET/.git" ]; then
  head_ref="$(git -C "$TARGET" rev-parse --abbrev-ref HEAD 2>/dev/null || true)"
  if [ "$head_ref" = "HEAD" ]; then
    for b in master main; do
      if git -C "$TARGET" show-ref --verify --quiet "refs/heads/$b"; then
        git -C "$TARGET" checkout "$b"
        echo "Checked out branch $b (was detached HEAD)."
        break
      fi
    done
  fi
fi

# --- 6. Instructions ---
echo
echo "Done. Agents installed at $TARGET"
echo
echo "Env: OpenCode reads ROUTER9_* from the process environment (host/container-injected)."
echo "For standalone runs without injected env:"
echo "  cp $TARGET/env.template $TARGET/.env      # fill real values"
echo "  set -a; . $TARGET/.env; set +a            # source explicitly (never auto-sourced)"
echo "See $TARGET/opencode.json for the portable OpenCode config."
