---
name: sprint-review-orchestrator
description: Automates the triage and orchestration of team merge requests (MRs) listed in a sprint or review document.
---

# /sprint-review-orchestrator

## Overview
Automates the triage and orchestration of team merge requests (MRs) listed in a sprint or review document.

## Usage
Run `/sprint-review-orchestrator <path-to-mr-list-file>`

## Logic
1. **Parse**: Reads the specified markdown file for MR/ticket sections.
2. **Filter**: Dedupes MRs, checks review status via `glab` or `git-review-cli`.
3. **Execution Order Decision (Phase 3)**: Assess MR titles & descriptions to determine parallel vs sequential execution:
   - **Parallel** (default when ambiguous): MRs with distinct ticket IDs and unrelated descriptions (different features/bugs).
   - **Sequential**: MRs sharing a ticket ID, referencing each other, or explicitly chained (e.g. "depends on MR !123", "part 2 of...", same feature branch prefix).
   - **Heuristics**: Same ticket prefix (e.g. `PROJ-42-*`), overlapping file paths in description, or explicit dependency keywords trigger sequential.
   - **Mixed sets**: Cluster MRs by ticket prefix. Run independent clusters in parallel; within a cluster, run chained MRs sequentially.
   - If heuristics are ambiguous or missing, default to parallel.
4. **Delegate (Phase 4 / Surface)**: For every pending MR, launches `@reviewer` child agent(s):
   - Parallel batch for independent MRs/clusters.
   - Sequential chain for dependent MRs — wait for the prior MR review to complete before launching the next, and pass the upstream MR's findings into the downstream reviewer's context.
5. **Phase 5: Comment Posting**: After findings are surfaced and triaged:
    - Findings are categorized (Ignore/Expected, Future Task, Ask Confirmation, Request Fix, Approve).
    - Construct per-MR note comments via `glab mr note <iid> --repo <group/repo> -m "<comment-text>"`.
    - Report note URLs per finding to the orchestrator.
6. **Enforced Conventions**:
    - **Docs**: Evaluation docs must be stored in `$(dirname <sprint-file>)/../notes/{YYYYMMDD}-{ticket-id}-{slug}.md` or standard `work/gitlab/sprints/{Sprint Name}/{YYYYMMDD}-{ticket-id}-{slug}.md`.
    - **Halt**: Agents MUST halt after Phase 4 (Surface) and wait for user approval before *posting* any comments to the MR platform.
    - **Scope**: Review only. No code edits, no branch management, no MR merges.

## Workflow Discipline
- **Project Root**: Detects from git root for each MR's identified service repository.
- **Independence**: Each MR agent runs in its own process.
- **Approval**: No file edits or comment posting without explicit user approval.
- **Reporting**: Agent reports to parent orchestrator with: `MR-ID`, `review-doc-path`, `risk-level`, and `summary-findings`.
