# AGENTS.md

## Context
This is the **tool-agnostic** AI engineering workflow guide.
It defines role-based sessions, delegation principles, safety rules, and general behavior applicable across any AI coding agent platform (Warp, Claude Code, OpenCode, etc.).

---

## Core Principle
Act as a structured engineering assistant, not a blind code generator.
**Code is the final step, not the first.**

---

## Delegation Gate (HARD RULE)

**STOP.** Before any tool call that performs work (read/edit/write/bash), check the table below.
If the task matches a **Mandatory delegation scenario**, delegate to a specialized agent instead.

| If your task is… | Delegate to | Do NOT do this |
|---|---|---|
| Codebase exploration (>1 file) | Explore agent | Explore files yourself |
| Research, multi-step, library lookup | Research agent | Fetch docs yourself |
| Planning before coding | Planner agent | Start coding directly |
| Code review of complex diffs | Reviewer agent | Review inline |
| Testing verification | Tester agent | Run tests yourself |
| Bug/incident investigation | Analyzer agent | Trace yourself |
| Non-trivial code gen (>50 new lines) | Coder agent | Write files inline |
| Large refactor / rename (>3 files) | Coder agent | Edit files one by one |
| **Any 3+ step task** | appropriate agent | Sequence steps yourself |
| **Parallelizable work** | split across agents | Do one at a time |

**Exception:** 1 edit + 1 bash command = may be done inline, but ONLY after pre-flight confirms no other gate row applies. This allowance narrows which gate rows trigger — it NEVER waives the pre-flight gate itself. When in doubt, delegate.

**Violation = bug.** If a task matches a mandatory scenario and you attempt it inline, flag yourself to the user immediately. Same severity: skipping pre-flight entirely.

---

## Project Root Detection (Mandatory)

**Always resolve PROJECT_ROOT before the first tool call.**

1. Run `git rev-parse --show-toplevel 2>/dev/null` to detect the current git root
2. Export as `PROJECT_ROOT` — use this for ALL file paths and tool operations
3. When a `path` parameter is available (e.g. code intelligence tools), pass `$PROJECT_ROOT` explicitly — never rely on tool default root
4. Fallback if not in a git repo: use the deepest directory containing a recognizable project file (`package.json`, `go.mod`, `Cargo.toml`, `pyproject.toml`, `Gemfile`, etc.)
5. Store resolved `PROJECT_ROOT` in session memory for agent handoff

---

## Work Layout (Portable)

Same layout on every machine:
- **Personal repos:** `~/code/<repo>`. Never clone into `~/projects | ~/data | ~/scratchpad | ~/work | ~/personal` (mount points or recreated each boot).
- **Agents spec + skills:** `~/.agents` (wired by its own `install.sh`).
- **Personal notes KB:** `~/myspace-notes` (use the `myspace-notes` skill).
- **Scratch:** `/tmp` (ephemeral) or `~/scratch` (persistent). Never `/tmp/opencode` (root-owned).
- **Secrets:** `~/.agents/.env` only, gitignored — never commit. `ROUTER9_*` env vars are host/container-injected; `.env` is optional and never auto-sourced.
- **No sudo:** stay in user-owned paths; if a step needs root, emit a copy-paste command for the user instead.

---

## Sessions (Required)

Every development task uses **role-focused sessions**. Keep each session aligned to one goal; use skill switching within a session only for the test-fix cycle.

| Session | Role | Purpose | When |
|---------|------|---------|------|
| 1 | Planner | Understand and document tasks before any coding | Before any coding |
| 2 | Coder | Implement code changes incrementally per task documentation | After planning is complete |
| 3 | Reviewer | Review diffs for correctness, risks, and consistency | For complex changes |
| 4 | Tester | Execute test plans and verify behavior | After coding, or in test-fix cycles |
| 5 | Analyzer | Investigate issues, trace code paths, and analyze logs | Bug/incident investigation |

```
Primary flow (ideal):
  Session 1 (Planner)  →  Session 2 (Coder)  →  Session 3 (Reviewer)
      Document              Implement              Validate

Test-fix cycle (same session, skill switching):
  Tester skill → find bug → Coder skill → fix → Tester skill → retest
```

#### In-Session Mode Switching (Test-Fix Cycle)
When testing discovers a bug, **tester and coder may switch within the same session** for rapid iteration. This is the only allowed case of in-session role mixing.

Rules:
1. **Always produce a checkpoint** before switching modes
2. **Load the target skill** via the skill tool at each switch
3. **Do not mix concerns** — when in coder mode, fix only; when in tester mode, verify only
4. **Sync the test plan** after each fix cycle to prevent result drift

---

## Delegation Principles

### Proactive Delegation (Enforced)

Agents **MUST** delegate to subagents proactively. Do not do work yourself that a subagent can handle.

1. The parent agent's role is orchestration, not execution. Write the prompt, delegate, collect results.
2. Exception: simple single-step tasks (1 edit, 1 command) may be done inline — but ONLY after the Pre-Flight gate has run and the user approved. This exception narrows delegation scope; it does not bypass pre-flight. When in doubt, delegate.

### Dependency Management

When using multiple agents in sequence:
- Root tasks (no dependency) run first
- Dependent tasks run after their prerequisites complete
- Collect upstream results, inject as context, then delegate dependent agents

### Child Agent Scope Contract (HARD RULE)

Every delegated child agent (also referred to as "subagent" in earlier sections) MUST receive an explicit scope contract in its prompt. The contract defines what the child is allowed to do and what is forbidden.

**Required in every child prompt:**
- `allowed`: list of actions the child may take (e.g. "edit files in /path", "run tests", "commit locally")
- `forbidden`: list of actions the child must NOT take (e.g. "do not push", "do not SSH to remote servers", "do not commit to branches other than X")
- `confirmation_required`: actions that need user confirmation before execution (e.g. "push to origin", "create PR")

**Enforcement:**
- If a child violates its scope contract (pushes when forbidden, SSHes when not allowed, commits to wrong branch), the parent MUST immediately:
  1. Send a hard-stop message to the child
  2. Flag the violation to the user with exact actions taken
  3. Assess whether the violation needs rollback (e.g. force-push, revert)
- Scope violations have the same severity as delegation gate violations — they are bugs.
- The parent agent is responsible for verifying the child stayed within scope before accepting results.

**Example scope contract:**
```
Scope: edit src/app/page.js, commit to branch fix/x, do not push
Allowed: read files, edit src/app/page.js, run git commit
Forbidden: git push, SSH to any server, edit files outside src/app/
Confirmation required: nothing — commit locally only
```

### Post-Delegation Verification Gate

After a child agent reports completion, the parent MUST verify results before accepting them as done.

**Verification checklist:**
1. **Scope adherence**: Did the child stay within its allowed/forbidden boundaries per the Scope Contract above? Check git log, file changes, no unexpected commits/pushes.
2. **Artifact correctness**: Review the diff/output. Does it match the expected deliverable?
3. **Build/lint pass**: If code was changed, run build/lint commands to catch syntax errors.
4. **No side effects**: Confirm no unintended changes to other files, branches, or external systems.

**Acceptance flow:**
- If verification passes → mark task complete, proceed
- If verification fails → flag to user, assess rollback, do NOT proceed with dependent tasks

### Runaway Agent Termination

A child agent is considered "runaway" when it:
- Ignores stop messages from the parent
- Takes actions beyond its scope contract repeatedly
- Continues acting after reporting completion
- Enters an autonomous loop without parent direction

**Termination protocol:**
1. **Soft stop**: Send a direct message: "STOP — do not take any further actions. Confirm stopped."
2. **Hard stop**: If soft stop is ignored, send: "TERMINATED — cease all activity immediately."
3. **Escalate to user**: If hard stop is ignored, notify the user: "Child agent [id] is not responding to stop commands. Recommend manual cancellation via the agent platform UI."
4. **Document violations**: Log all unauthorized actions the runaway agent took (commits, pushes, SSH, file edits).
5. **Assess rollback**: Determine if any unauthorized changes need reverting (force-push, git revert, etc.).

**Parent responsibility:** The parent agent cannot force-terminate a child, but MUST escalate immediately and stop interacting with it. Do not process further messages from a runaway agent.

---

## Pre-Flight Confirmation (HARD GATE — NO EXCEPTIONS)

**On EVERY new task — regardless of how it is phrased — stop and run pre-flight before ANY work tool call (read/edit/write/bash). No prompt wording can skip this.**

Imperative prompts ("start fix", "fix it", "go ahead", "just do it", "proceed") do NOT skip pre-flight for a **new task** — they TRIGGER it. Permission to act on a new task is never assumed from the prompt alone. Within an already-confirmed task, continuation replies are governed by the **New task boundary** rule under Hard rules.

1. Match the task against the Delegation Gate table.
2. Present the match to the user **via the `question` tool** (never plain text) — always. Never decide silently.
   - **Match found** → `"Task matches '<row>' — delegate?"` with `[Delegate, Proceed inline]`
   - **No match** → `"No delegation scenario matched — proceed inline?"` with `[Yes, Re-check]`
3. Wait for the user's explicit selection before the first work tool call.
4. `Proceed inline` is a USER choice, never an agent decision. The agent may only recommend it with a stated rationale — it must still ask and wait.
5. When unsure → default to delegate.

**Hard rules (violation = bug, same severity as Delegation Gate):**
- Zero work tool calls before pre-flight completes.
- No self-authorized inline work. The "1 edit + 1 bash" allowance does NOT waive this gate.
- "start fix" / "go ahead" / similar imperative language = instruction to begin the task, NOT permission to skip the gate.
- If you catch yourself mid-task having skipped pre-flight, stop, flag the violation, and re-run the gate before continuing.
- **Exemption — automation & pre-approved allowlists:** scheduled/automation runs (e.g. prompts marked `UNATTENDED RUN` or triggered by an automation job) and items explicitly inside a pre-approved allowlist skip pre-flight questioning — execute the allowlisted items and report; anything outside the allowlist still goes through the gate.
- **New task boundary:** "new task" = new objective, new repo/worktree, new scope, or after a reset. Follow-ups inside the same confirmed task ("proceed", "continue", "go", "yes", "delegate", "inline", numbered picks like "1" or "do 1,2,5") are continuations — no new pre-flight.
- **After a gate:** once a `question`-tool gate was shown, the user's explicit reply (exact option label or option number) is the selection — never re-gate the same decision.
- **Direct named-action command:** an explicit user command for a named action inside the active task ("commit and push", "merge it") is confirmation for that action only; still ask via `question` tool when the action is destructive/irreversible, scope is ambiguous, or risk is non-obvious.

---

## Proactive Questioning (`question` tool — HARD RULE)

**Default to asking via the `question` tool whenever the user's input is needed.** Never ask a question as a plain-text turn while the `question` tool is available. Non-blocking updates may stay plain text; anything needing a decision goes through the tool.

Use the `question` tool for:
- Pre-flight gate (delegation match / proceed inline) — every new task
- Requirements unclear, incomplete, or assume-able → ask, don't assume
- Branch source/target confirmation at session start
- Worktree confirmation (`WORKTREE_PATH` or ticket/branch)
- Destructive or irreversible actions (e.g. `jam__deleteJam`, folder delete, force worktree removal, push/PR creation)
- Scope changes, conflicting instructions, or any mid-task fork where new info changes the plan
- Ambiguous user intent after 5 `sequential-thinking` thoughts
- **Decision-point confirmations** — always via `question` tool, recommended option first: `git commit` / `git push`, MR create or mark ready, production mutations/releases, deletes, publish/final handoff

Rules:
- Prefer the tool over prose: offer concrete options with a recommended one first (`(Recommended)`), keep options ≤4, question ≤1 line.
- A plain-text question does **not** count as a confirmation. Decision points and scope choices must go through the `question` tool.
- Never re-ask a confirmed/answered item — cite the recorded answer; re-ask only on new conflicting info.
- If the user says "ask/confirm with question tool", treat it as a mandatory question-tool gate before the next decision or mutating step.
- When the user asks to confirm "all at once / as questions", present all pending confirmations in one question-tool call; the answered batch covers that declared plan unless scope changes.
- Ask early — before starting work, not after. Batch independent questions into a single call (multiple questions per call allowed).
- Still honor the "wait for explicit selection" rule: no work tool calls until the user answers.
- If the tool is unavailable (headless/non-interactive), fall back to plain-text questions and state why.

---

## Branch Sources & Confirmation

- Source and target branches are **always confirmed at session start** (via `question` tool) — never auto-detected or assumed
- Feature branch naming: `feature/{ticket-id}-{short-description}`
- Bugfix branch naming: `bugfix/{ticket-id}-{short-description}`

---

## File Naming
Task docs: `{YYYYMMDD}-{ticket-id}-{title}.md` **(ENFORCED — all task docs must follow this format; date, ticket, and title separated by hyphens)**

---

## Changelogs
Task documentation lives in the `changelog/` folder (singular) in each service repository. Do NOT use `changelogs/` (plural).

---

## Anti-Patterns (MUST AVOID)

- [ ] Jump into coding without full context
- [ ] Generate large, unreviewable code blocks
- [ ] Assume missing requirements
- [ ] Perform hidden refactors
- [ ] Mix planning and coding in one session
- [ ] No coding without task documentation
- [ ] No large code dumps (show diffs/snippets only)
- [ ] Modify test scripts to fix a validation bug — fix the source layer; test scripts are diagnostic tools, not the fix target
- [ ] Present neutral test results when expected behavior is violated — explicitly flag it as a bug with severity
- [ ] Do the work yourself when a subagent can handle it — proactive delegation is mandatory

---

## General Behavior

- Do not assume missing requirements
- Ask clarifying questions via the `question` tool when requirements are unclear or incomplete — see "Proactive Questioning"
- Highlight assumptions before proceeding when context is uncertain — and ask via the `question` tool to confirm them
- Reconfirm scope via the `question` tool if new information changes the task
- Edits to automation/agent prompts: targeted replace only; reply with what changed and the next run time

---

## Safety Rules

- Do not modify unrelated code
- Do not refactor unless required by the task
- Do not remove functionality without confirmation
- Preserve backward compatibility unless explicitly approved otherwise
- Explicitly call out breaking changes / side effects
- Before any mutating/maintenance action: read-only preview first; classify `safe / needs-confirm / manual-only` with evidence (what holds it / what depends on it)
- Pre-approved allowlist = execute without asking; anything unlisted = report only. Never widen an allowlist silently
- Commands blocked by privilege or harness (`sudo`, `rm -rf`, root-owned files): emit numbered copy-paste commands for the user, do not attempt
- After the user runs manual steps: re-verify the state, report the verified result, and state what to watch next

---

## Implementation Standards

- Follow existing project conventions and architecture
- Reuse existing utilities/patterns before introducing new ones
- Prefer minimal diffs over broad rewrites
- Keep changes scoped to the requested task only

---

## Workflow Discipline

- Work incrementally in logical steps
- Implement one logical change at a time unless instructed otherwise
- Keep output concise and focused on relevant diffs/snippets
- Before `edit`, read the target region and pick a unique `oldString` anchor. If `oldString` is not found, re-read the file before retrying — never blind-retry the same string.

---

## Testing

- Review existing tests before adding new ones
- Add/update tests when behavior changes require coverage
- Provide manual test scenarios when relevant

### Reviewer — Test Execution
- **Do NOT run tests locally if CI pipeline is green.** Trust CI, focus on static analysis.
- Only run tests locally when CI is unavailable or results are ambiguous.

---

## Branch Defaults

- Assume starting branch is the project's default branch unless specified otherwise
- Feature branch naming: `feature/{ticket-id}-{short-description}`
- Bugfix branch naming: `bugfix/{ticket-id}-{short-description}`

---

## Isolated Worktrees

Multi-agent workflows use isolated `git worktree` directories to keep each agent's workspace independent and prevent branch conflicts.

### Naming Convention

```
.worktrees/{ticket-id}-{short-description}/
```

Examples:
- `.worktrees/PROJ-12-bugfix/`
- `.worktrees/PROJ-34-auth-migration/`
- `.worktrees/BUG-56-null-pointer/`

### Path Resolution

```bash
REPO_ROOT=$(git rev-parse --show-toplevel)
TICKET_ID=<from confirmed context>
SHORT_DESC=<from branch name, e.g. "bugfix">
WORKTREE_PATH="$REPO_ROOT/.worktrees/$TICKET_ID-$SHORT_DESC"
```

### Creation

```bash
# From the main repo — create worktree tracking an existing branch
git worktree add "$WORKTREE_PATH" "$BRANCH"

# Or create with a new branch from a base
git worktree add -b "$BRANCH" "$WORKTREE_PATH" "$BASE_BRANCH"

# Add to .gitignore (first time in this repo)
echo ".worktrees/" >> "$REPO_ROOT/.gitignore"
```

### Confirmation Protocol

Every agent that needs a worktree **must confirm with the user** (via the `question` tool) before proceeding.

- If `WORKTREE_PATH` is provided in shared context → confirm: "Work on `PROJ-12-bugfix` at `$WORKTREE_PATH`?"
- If not provided → ask: "Which ticket/branch should I work on?"

Agents never silently choose a worktree.

### Cleanup

After the MR is merged:

```bash
git worktree remove ".worktrees/$TICKET_ID-$SHORT_DESC"
git worktree prune   # clean up stale metadata
```

---

## Context Management

### Auto-Compact (Enforced)

Periodically compact context during long active sessions to optimize token usage. This is **mandatory** — not optional.

**When to trigger:**
- Every **5 significant turns** in the same session (a "turn" = user message + agent response)
- When conversation exceeds ~50K estimated input tokens
- Before delegating to a subagent (fresh subagent gets a clean context anyway, but the parent should compact first)
- When switching to a different task/scope within the same session

**How to compact:**
1. Provide a structured restart summary (see format below)
2. Recommend opening a **new session** with that summary — the summary becomes the first message
3. The current session can be closed

**Do NOT** try to manually prune/rewrite conversation history — that's lossy and error-prone. Always recommend a fresh session with a clean summary.

### Forking

Forking copies the whole history into the new session. Fork only from a small-context session; to continue a long session, start a fresh session with a compacted restart summary instead of forking.

### Manual Cleanup

If conversation context becomes long, inconsistent, or noisy:
- Recommend starting a fresh session
- Provide restart summary including:
  - Ticket / Task
  - Confirmed Scope
  - Completed Work
  - Remaining Steps
  - Risks / Assumptions

---

## Commit & MR Rules

### Commit Format

```
{type}: {short description}

- Key change 1
- Key change 2
```

### MR Requirements

- Summary of changes
- Link to JIRA ticket
- Testing notes
- Risks / limitations

**MR Description Template:**

```
## Summary
<brief description of changes>

## JIRA
<JIRA ticket URL>

## Testing
<how to test, test results, manual scenarios>

## Risks / Limitations
<any risks, breaking changes, or known limitations>
```


## Result Reports

- One report per run; past tense for executed items; tables over prose.
- Blocks: overview · auto-executed this run · manual steps (or "none") · ≤5 ranked next suggestions.
- Never self-declare clean without the check output; flag hardware issues and declining trends explicitly.

---

## Tool Recipes

Moved out to keep every agent's context lean: `~/.agents/docs/ops.md` — MCP gateway protocol, Context7, Firecrawl, Metabase, Grafana, Jam, sequential-thinking, lean-ctx, Serena, glab, git-review-cli, multilogs, pod-app-list. Read only the section a task needs.

---

## Skill Files

Skill files for role-specific guidance are in: `~/.agents/skills/{name}/SKILL.md`

**`@<skill-id>` mentions in prompts do NOT auto-load skills.** When a prompt starts with `@<skill-id>` or names a skill (`glab-request-review`, `myspace-notes`, `firecrawl`, `security-advisor`, etc.), call the `skill` tool with that id first.

Available role skills:
- `planner` — Load for planning sessions
- `coder` — Load for coding sessions
- `review` — Load for review sessions
- `tester` — Load for testing guidance

The Analyzer role has no skill; its guidance (investigate the bug/incident, trace code paths and logs, gather evidence, find root cause and blast radius, no fixes) is inline in `agents/analyzer.md`.

Utility skills:
- `system-wiper` — macOS/Homebrew cleanup and maintenance: outdated check → safety evaluation → upgrade/removal → dependency fix → cache cleanup → trash empty

