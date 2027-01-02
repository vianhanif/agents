# agents

Tool-agnostic AI-engineering workflow: role-based sessions, delegation gate, session chain, MCP wiring.

Drop-in `~/.agents/` for any agent harness (Warp, Claude Code, OpenCode, Hermes, etc.).

## What's inside

- `AGENTS.md` — the workflow spec: delegation gate, session chain, safety rules, MCP protocols.
- `agents/` — v2 subagent definitions (`planner`, `coder`, `reviewer`, `tester`, `analyzer`); symlinked to `~/.config/opencode/agents` by `install.sh`.
- `skills/` — role skills (`planner`, `coder`, `review`, `tester`), collaboration/devops skills (`glab-request-review`, `mac-compromise-scan`, `ask-session`), and utility skills (`firecrawl`, `context7-mcp`, `security-advisor`, `aws-account-audit`, `writer`, `blog-writer`, `system-wiper`, `myspace-notes`).
- `mcp.json` — MCP client config pointing at the 9router-gateway with env-var placeholders.
- `env.template` — documented env vars. `.env` is **optional** and only used for standalone runs (never auto-sourced).
- `install.sh` — moves the repo into `~/.agents` and wires the symlinks.

## Install

```bash
git clone https://github.com/<you>/agents.git ~/agents
cd ~/agents
./install.sh
```

`install.sh` does:
1. Moves the cloned repo into `~/.agents` (backs up any existing `~/.agents` first).
2. Does **not** create `.env` — env vars (`ROUTER9_*`) are expected from the host/container process environment.
3. Symlinks `~/.config/opencode/AGENTS.md -> ~/.agents/AGENTS.md` and `~/.config/opencode/agents -> ~/.agents/agents` (if `~/.config/opencode` exists). Existing non-symlink files/dirs are backed up first.
4. Fixes a detached HEAD by checking out `master` or `main`.

Env vars are injected by the host/container. For a standalone run with no injected env:
```bash
cp ~/.agents/env.template ~/.agents/.env   # fill in real values
set -a; . ~/.agents/.env; set +a           # source explicitly — never auto-source
```

## Update

```bash
cd ~/.agents
git pull
```

## Uninstall

```bash
rm -rf ~/.agents
# your ~/.agents.bak.<timestamp> (if any) is untouched
```

## Design principles

- **Delegation gate.** Before any work tool call, the agent matches the task against a table of mandatory delegation scenarios. Match = delegate. No match = ask before proceeding inline.
- **Role-focused sessions.** One goal per session: Planner → Coder → Reviewer → Tester → Analyzer. The only allowed in-session mixing is the test-fix cycle (Tester ↔ Coder).
- **Pre-flight confirmation.** Before any work tool call on a new task, the agent stops and confirms delegation intent with the user. Imperative wording ("start fix", "go ahead") triggers pre-flight, it doesn't skip it.
- **Isolated worktrees.** Multi-agent workflows use `.worktrees/{ticket-id}-{short-description}/` to keep each agent's workspace independent.

See `AGENTS.md` for the full spec.

## License

MIT.
