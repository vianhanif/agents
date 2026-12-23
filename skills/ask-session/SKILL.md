---
name: ask-session
description: |
  Prompt an existing separate OpenCode session with reviewed notes instead of doing the work in the current session. Use when the user says "ask that session", "prompt session X", "hand this to the MR Review Convention session", "continue it there", or wants follow-up notes delivered to another session. Covers finding the session, composing the notes, sending the prompt, and confirming delivery without polling.
---

# Ask Session

Deliver notes/handoff to an **existing** OpenCode session and let it continue the work in its own context.

## When to use
- User wants another named session updated ("ask this session…", "prompt it there with your notes").
- Follow-up belongs to a session with the right context/agent (e.g. a long-running convention/design session).
- You have review notes, findings, or a scoped ask to hand over.

Do **not** use for: spawning new work (use `subagent` or `tools.opencode.session.create`), or when the user wants this session to do the task.

## Procedure

### 1. Find the target session (read-only)
```bash
python3 - <<'EOF'
import sqlite3
con = sqlite3.connect('file:/Users/pid-user/.local/share/opencode/opencode.db?mode=ro', uri=True)
c = con.cursor()
for r in c.execute("""SELECT id, title, directory, time_updated FROM session_v2
  WHERE title LIKE ? ORDER BY time_updated DESC LIMIT 10""", ('%TITLE%',)):
    print(r)
EOF
```
- Match title case-insensitively; prefer the most recently updated root (`parent_id IS NULL`).
- Exclude unattended `[review@…]` poller sessions unless that is the explicit target.
- If several candidates or the match is fuzzy, confirm with the user via `question` tool: "Prompt session `<title>` (`<id>`)?" — never silently pick.

### 2. Compose the notes
- State the source context ("follow-up from …"), the updated conventions/findings, and the **explicit ask**.
- Ask for the review-first pattern when the target will act on a repo: read-only inspect → gap report + exact minimal edits → wait for user confirmation before editing.
- Reference the repo/paths, target files, and what "done" looks like.
- Include the constraint: no polling, no duplicate re-asks, respect scope contracts.
- **Never include secrets, tokens, API keys, or credentials.**

### 3. Send it
Build JSON once (avoid shell-quoting bugs), then POST:
```bash
# write {"text":"..."} with python/json, e.g. to
# /private/var/folders/3j/_5lg_8_n1xn5py6qc_mv6ph00000gp/T/opencode/prompt.json
opencode api post /api/session/<sessionID>/prompt \
  --data "$(cat /private/var/folders/3j/_5lg_8_n1xn5py6qc_mv6ph00000gp/T/opencode/prompt.json)"
```
Wire shape: `{ "text": "<notes>" }` (optional `id` for idempotent retries, `resume: false` to queue in the inbox without starting the agent, `metadata` not shown to the model). Response returns `data.id` (message id) and `data.sessionID`.

### 4. Confirm, don't poll
- Reply with: target session title/id, message id, one-line summary of notes.
- Do **not** sleep, poll, or re-read the DB waiting for completion. The user or the session's own report closes the loop.
- If the user asks for its result later, read the newest messages read-only:
  ```sql
  SELECT seq, type, data FROM session_message
  WHERE session_id='<id>' ORDER BY seq DESC LIMIT 10;
  ```

## Safety
- Sending a prompt executes the target session's own agent and tools — confirm the target + payload with the user (`question` tool) before sending when not already explicit.
- Keep the ask read-only-first when the target may edit production/prod-adjacent repos.
- One handoff message, no duplicate sends; reuse the message `id` if a retry is needed.
