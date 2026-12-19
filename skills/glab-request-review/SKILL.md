---
name: glab-request-review
description: Ask glab-worker to auto-review a GitLab MR, including sequential re-review after fixes. Trigger when the user says "ask glab-worker to review", "add me as reviewer and ask review on MR X", "trigger auto-review", "re-request review after fixes", "check reviews, confirm ready/fix, then @glab-request-review again", or gives an MR URL/iid and wants the review bot to pick it up. This skill does NOT perform a code review — it only queues one; use the `review` skill to review code yourself.
---

# Request glab-worker Review

Thin prompt skill: ensure an MR is visible to the glab-worker poller, then post one self-mention ask comment. First request and sequential re-request after fixes both post a single plain ask. **Not a code review.** If the user wants a review written, use `review`.

## How glab-worker picks up work

- Polls every **60s**.
- Only `group-pasarpolis` (`pasarpolis/*` projects), account `alvian.r.hanif`, `assigned_reviewer` filter, `allow_self_mention: true`, `post_mode: auto`.
- Requires a local checkout at `~/Documents/work/gitlab/<repo>`.
- One OpenCode session per MR (`[review@<author>] <project>!<iid>`) is reused across head updates. A repeat ask resumes that session with a follow-up preamble (new/previous head SHA, new ask); prior turns are evidence only and the review stages re-run against the current head. A fresh session is created only when the old session is missing, busy, or its target/profile/model/checkout no longer matches.
- A pending guard blocks any in-flight run for the same MR; claims are keyed by MR + head SHA + ask note id.

### Trigger conditions

- **Others' MR** (author ≠ `alvian.r.hanif`): needs **BOTH**
  1. `alvian.r.hanif` added as **reviewer**, AND
  2. a comment containing `@alvian.r.hanif` asking for review.
  - Mention alone: rejected by the `assigned_reviewer` filter.
  - Reviewer alone: no ask comment → not triggered.
  - On repeat asks the reviewer is already listed, so only the comment is needed.
- **Own MR** (author == `alvian.r.hanif`): self-mention bypasses the reviewer requirement. **Do not add self as reviewer** (GitLab self-approval/reviewer restrictions; may fail). Post the ask comment only.
  - Warning: poller self-mention discovery is unreliable; the webhook note event path may be needed. Report this caveat.

### Ask vs reply markers

- An **ask** = any non-system note containing `@alvian.r.hanif` that does NOT match reply markers:
  `## review`, `review summary`, `## findings`, fenced `suggestion` block, `**review`, `**verdict:` (case-insensitive).
- A **reply** = any non-system note authored by `alvian.r.hanif` (our ack, our review note, or any review-shaped note). Worker only acts if the newest ask is **strictly newer** than the newest reply.
- Keep the ask comment plain: `@alvian.r.hanif please review this MR` (re-ask: `@alvian.r.hanif please re-review this MR`) — no reply markers.

## Workflow (first request or sequential re-request)

1. **Resolve MR**
   - From URL (`https://gitlab.com/group/repo/-/merge_requests/<iid>`), `group/repo!<iid>`, or `<iid>` + repo from cwd.
   - Derive `-R <repo>` and the URL-encoded project path `projects/<enc>`.

2. **Read MR state (read-only)**
   - `glab api projects/<enc>/merge_requests/<iid>` — author, reviewers, state, head `sha`.
   - `glab api "projects/<enc>/merge_requests/<iid>/notes?per_page=100"` — existing notes (system + user).
   - For a re-request, confirm fixes are already pushed to the MR source branch (check current head `sha` / latest commits against the last reviewed SHA). The worker reviews the MR's current head at pickup; a re-ask without new commits reviews the same head again.
   - Warn (and ask before proceeding) if:
     - project is not `pasarpolis/*` (outside poller scope),
     - MR is draft or closed/merged,
     - MR idle > 7 days,
     - local checkout `~/Documents/work/gitlab/<repo-basename>` is missing.

3. **Idempotency check**
   - Reviewer already listed → skip adding.
   - An unresolved ask already exists (`@alvian.r.hanif` note, not reply-marked, newer than newest non-ask reply) → **report instead of duplicating**; do not post again.
   - Newest reply is our latest review and fixes are pushed, with no newer ask → a re-ask is needed.
   - Use judgement; keep it short.

4. **Confirm before mutating**
   - Confirm the exact mutating MR action(s) with the user via the `question` tool before posting/updating.

5. **Execute** (others' MR only add reviewer when absent):
   ```bash
   # Add reviewer only if absent (first request). The `+` appends — never omit it,
   # or existing reviewers get replaced. Skip on re-requests: already listed.
   glab mr update <iid> -R <repo> --reviewer +alvian.r.hanif --yes

   # Post the plain ask comment (own MR: this step only)
   glab mr note create <iid> -R <repo> -m "@alvian.r.hanif please review this MR"
   ```

6. **Report**
   - Reviewer state (present/added/skipped), note id/URL as returned by glab, expected pickup ≤ 60s.
   - On a repeat ask, report that the worker resumes the MR's existing session when reusable (fresh session only as fallback).
   - Never edit code, approve, resolve threads, merge, or push.

## Sequential requests (MR updated after review)

For prompts like “check reviews, confirm ready/fix, then proceed and @glab-request-review again if needed”, or when the owner pushed fix commits after the bot's review:

1. **Review/fix phase** belongs to `review` and normal coding flow — verify findings are addressed and commits are pushed on the MR source branch **before** re-asking.
2. **Check notes** for idempotency: if an unanswered ask already exists (ask newer than the newest reply), report it and stop; do not post another comment.
3. **Skip reviewer update**: `alvian.r.hanif` is already attached (others' MR) or must not be attached (own MR).
4. **Post exactly one plain re-ask** (no review content, no reply markers, no thread edits):
   ```bash
   glab mr note create <iid> -R <repo> -m "@alvian.r.hanif please re-review this MR"
   ```
5. **Report** the note id/URL. The comment must be newer than the latest review note; the worker then resumes the MR's existing session with the new head SHA and re-runs the stages from scratch for that head.

## Safety

- All mutating MR actions require explicit user confirmation.
- No secrets or tokens in commands.
- Never fabricate note ids/URLs — report only what glab returned.
