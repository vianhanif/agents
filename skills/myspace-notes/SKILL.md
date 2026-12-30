---
name: myspace-notes
description: Assess ongoing personal work to extract durable knowledge into the isolated `myspace-notes` repo (github.com/vianhanif/myspace-notes), and retrieve prior knowledge before new work. Trigger cues: "save notes", "remember this", "what do my notes say", working on a recurring project.
---

# myspace-notes

Keep a durable, private knowledge base of my ongoing work. The repo lives at
`github.com/vianhanif/myspace-notes` (private); a local clone sits at
`~/myspace-notes` (or wherever the user keeps it). Its own `AGENTS.md` holds the
full operating rules — this skill is the trigger + flow that points to it.

## Folder map (in the repo)

```
inbox/                     unfiled quick captures
notes/projects/<slug>/README.md   one README per project
notes/facts/<topic>.md     durable how-things-work notes
notes/decisions/YYYYMMDD-<slug>.md dated decision records
notes/people/<name>.md     collaborator context
journal/YYYY-MM-DD.md      daily working log
templates/                 note.md, decision.md, project.md
```

## Retrieve (before starting work)

1. Know which project / topic this touches.
2. `grep -r` (or search) `notes/{projects,facts,decisions,people}` and `journal/`
   for relevant prior knowledge.
3. Reuse it; do not re-derive what is already filed. Note gaps worth capturing later.

## Capture (after meaningful work)

1. **Assess** — is there durable knowledge beyond this task? Skip ephemeral chatter.
2. **Extract** — facts, decisions, project state, people.
3. **File** by the naming rules above; unsure → `inbox/`. Update a project README
   rather than duplicating. Use `templates/` as the shape. Link notes with relative
   markdown links. No secrets, keys, tokens, or PII beyond trusted context.

## Repo + sync

- Read/write the working tree, then commit and push to `origin master`:
  `git -c credential.helper='!gh auth git-credential' push`.
- Commit style: `notes: capture <topic>` / `notes: update <project>`.
- Never store credentials in the repo.
