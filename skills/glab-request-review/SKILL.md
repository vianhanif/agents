---
name: glab-request-review
description: Ask glab-worker to auto-review a GitLab MR by adding the reviewer account and posting a self-mention ask comment. Trigger when the user says "ask glab-worker to review", "add me as reviewer and ask review on MR X", "trigger auto-review", or gives an MR URL/iid and wants the review bot to pick it up. This skill does NOT perform a code review — it only queues one; use the `review` skill to review code yourself.
---

# Request glab-worker Review

Thin prompt skill: ensure an MR is visible to the glab-worker poller, then post one self-mention ask comment. **Not a code review.** If the user wants a review written, use `review`.

## How glab-worker picks up work

- Polls every **60s**.
- Only `group-pasarpolis` (`pasarpolis/*` projects), account `alvian.r.hanif`, `assigned_reviewer` filter, `allow_self_mention: true`, `post_mode: auto`.
- Requires a local checkout at `~/Documents/work/gitlab/<repo>`.
- Claim/pending dedupe is per **MR + head SHA**.

### Trigger conditions

- **Others' MR** (author ≠ `alvian.r.hanif`): needs **BOTH**
  1. `alvian.r.hanif` added as **reviewer**, AND
  2. a comment containing `@alvian.r.hanif` asking for review.
  - Mention alone: rejected by the `assigned_reviewer` filter.
  - Reviewer alone: no ask comment → not triggered.
- **Own MR** (author == `alvian.r.hanif`): self-mention bypasses the reviewer requirement. **Do not add self as reviewer** (GitLab self-approval/reviewer restrictions; may fail). Post the ask comment only.
  - Warning: poller self-mention discovery is unreliable; the webhook note event path may be needed. Report this caveat.

### Ask vs reply markers

- An **ask** = any non-system note containing `@alvian.r.hanif` that does NOT match reply markers:
  `## review`, `review summary`, `## findings`, fenced `suggestion` block, `**review`, `**verdict:` (case-insensitive).
- Keep the ask comment plain: `@alvian.r.hanif please review this MR` — no reply markers.
- Worker only acts if the newest ask is **strictly newer** than the newest reply.

## Workflow

1. **Resolve MR**
   - From URL (`https://gitlab.com/group/repo/-/merge_requests/<iid>`), `group/repo!<iid>`, or `<iid>` + repo from cwd.
   - Derive `-R <repo>` and the URL-encoded project path `projects/<enc>`.

2. **Read MR state (read-only)**
   - `glab api projects/<enc>/merge_requests/<iid>` — author, reviewers, state, head `sha`.
   - `glab api "projects/<enc>/merge_requests/<iid>/notes?per_page=100"` — existing notes (system + user).
   - Warn (and ask before proceeding) if:
     - project is not `pasarpolis/*` (outside poller scope),
     - MR is draft or closed/merged,
     - MR idle > 7 days,
     - local checkout `~/Documents/work/gitlab/<repo-basename>` is missing.

3. **Idempotency check**
   - Reviewer already listed → skip adding.
   - An unresolved ask already exists (`@alvian.r.hanif` note, not reply-marked, newer than newest non-ask reply) → **report instead of duplicating**; do not post again.
   - Use judgement; keep it short.

4. **Confirm before mutating**
   - Confirm the exact mutating MR action(s) with the user via the `question` tool before posting/updating.

5. **Execute** (others' MR only add reviewer when absent):
   ```bash
   # Add reviewer only if absent. The `+` appends — never omit it,
   # or existing reviewers get replaced.
   glab mr update <iid> -R <repo> --reviewer +alvian.r.hanif --yes

   # Post the plain ask comment (own MR: this step only)
   glab mr note create <iid> -R <repo> -m "@alvian.r.hanif please review this MR"
   ```

6. **Report**
   - Reviewer state (present/added/skipped), note id/URL as returned by glab, expected pickup ≤ 60s.
   - Never edit code, approve, resolve threads, merge, or push.

## Safety

- All mutating MR actions require explicit user confirmation.
- No secrets or tokens in commands.
- Never fabricate note ids/URLs — report only what glab returned.
