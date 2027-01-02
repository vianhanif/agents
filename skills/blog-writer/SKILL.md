---
name: blog-writer
description: Daily blog story drafter for vianhanif.github.io — queue a future-dated draft, fact-check it against the session archive, write it in simple English, add a diagram when it clarifies, and prepare LinkedIn/Medium syndication behind a PR gate. Use for drafting, rewriting, or reviewing blog posts and their syndication copy.
---

# Blog writer

One story per run. Draft, fact-check, review, syndicate. The human gate is the PR; never merge or publish.

> Source of truth: the daily automation's own prompt is the live, self-contained fallback — it runs even if this skill file is missing. Keep the two in sync; when you edit one, mirror the other.

## Publishing loop

- Sync first: blog repo `main`, then the read-only session archive (`vianhanif/opencode-sessions`) with a shallow fetch.
- Pick the next publish anchor: max claimed future date + 3 days (or today + 3), stepping +3 until free. Claimed = future `_posts`/`_linkedin`/`_medium` files + open `draft/digest-YYYYMMDD` PRs.
- Branch `draft/digest-<YYYYMMDD>`, one PR per story. Never merge, never publish.
- On a post's publish date, finalize its `_linkedin`/`_medium` prep in a `status: ready` PR (Medium copy + canonical; LinkedIn teaser + blog-link comment). LinkedIn scheduling is a manual `workflow_dispatch` of the Publora workflow after that PR merges.
- Publora free limits: 15 posts/month, 3 active scheduled posts, first comment best-effort.
- The post image is the LinkedIn media and the link preview. Frontmatter `image` only; never also embed it inline (the theme renders it at the top).

## Story kinds (pick one per run, vary from recent posts)

1. **Activity digest** — merged GitHub + GitLab activity read as one narrative. One worth-telling story, not a changelog.
2. **Retrospective** — a RETRO, not a timeline. Present-tense synthesis: expectations vs outcomes, what changed in practice/understanding, what I'd do differently, what it means now. History is evidence, not structure.
3. **Coding-practice deep-dive** — a real, non-trivial practice from the codebase. Read the code and its traces (`git log -p`, `git blame`, `rg`, call paths, tests), not commit messages alone. Verify with file + commit refs. Anonymize office/private code.

## Editorial rules

- **Architecture over gotcha.** Write about the intended architecture and the reasoning: contracts, constraints, trade-offs, why the shape is what it is. Never frame a post around a trivial mistake, a doc-vs-code mismatch, a typo, or a gotcha headline. Such a gap is context at most.
- Engineering lessons, not a mistake/fix chronicle. Omit too-obvious or trivially fixed problems. Compress mundane fixes.
- Structure: Problem → What I did / architecture → Finding → **Final findings** (transferable lessons).
- ~400–600 words unless the topic needs more. First person, active voice.

## Language

- **Simple English for a non-native reader.** ~20-word sentences max, one idea per sentence, short paragraphs, common words, active voice. No idioms, metaphors, wordplay or clever phrasing. Gloss a technical term on first use. If a sentence needs a second read, rewrite it.
- The title names the system and scope, never a vague hook. The intro states what this is, what it covers, and why it matters before any detail.
- **Code as snippets.** Explaining code means a short fenced block (5–15 exact lines, `file:line` or commit reference). Inline code only for names, paths, commands, single tokens. Never invent code — copy it from the repo at the cited commit.

## Diagram when it clarifies

Ask whether a diagram makes the architecture or flow clear at first glance.

- Yes (architecture, multi-component flow, trust layers, pipelines, data paths): build a presentable 1200x630 diagram as code (SVG → PNG; dark gradient, accent palette, mono font; boxes, arrows, labels). Set it as `image.path` + `alt` only; do not embed inline.
- No (pure narrative, opinion, retro): keep the title card.

## Fact-check (mandatory)

- Extract every factual claim. Verify code/repo claims against the actual source (file path + commit/line). Verify "what I did/thought" claims against the session archive.
- Verdict per claim: supported (cite the session id or code ref), unsupported, or conflicts. Publish only supported claims; flag the rest `[needs source]` in the PR.
- Treat `‹redacted…›` as absent. Never reconstruct it. A raw-looking secret anywhere: stop, do not echo, report the file path only.
- Never commit or paste the archive; at most one short quoted sentence per claim in the PR.
- **Adoption and scope claims:** state exactly who runs a tool and on whose work — reviews I run vs MRs I authored; solo-run vs team aware/satisfied vs team adoption. Never blur or overstate; ask when unknown.

## Public safety

- Public repo. No employer, company, or client names; no internal project, service, repo, role, host, ticket id, or handle. Office work appears only as an anonymized, transferable lesson.
- **Voice for work stories:** use "we/our" for team work and team decisions; "I" only for personal actions or beliefs. Balance to the facts; never imply solo credit.
- No secrets, tokens, keys, internal IPs, or private repo links. Cite public sources only.
- The post never mentions LinkedIn, Medium, prep files, or syndication.

## Syndication prep

- `_linkedin/`: a **teaser**, not a summary. First two lines hook with tension or a counterintuitive claim; promise the specific payoff; tease 2–3 concrete details without giving away the ending; CTA to the blog link in the first comment. Plain language, `blog_post:` frontmatter, `Full story → <blog URL>` comment, Publora note.
- `_medium/`: plain-language mirror of the post's arc and Final findings. Tags equal post tags. Canonical URL = blog permalink. Sources, timing, notes.
- Title/date/tags synced across post + Medium; LinkedIn has no tags.
- **No Medium link in LinkedIn** while Medium publishing is manual; link the blog only. Revert when Medium is automated.

## Workflow mechanics

- Read the public repo `AGENTS.md` for writing conventions and the private `writer` skill for the cold-read pipeline.
- Cold-read with a technical reviewer and a human-perspective reviewer; apply verified fixes once; re-run; proceed below 90% with scores in the PR.
- PR body: summary, target date, thumbnail/diagram source, reviewer scores, fact-check table (claim → verdict → source), open flags.
- Only the PR is the human gate. Never auto-post anywhere.
