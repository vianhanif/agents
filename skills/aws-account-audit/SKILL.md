---
name: aws-account-audit
description: Read-only posture audit of a live AWS account using the session's credential profile. Use for AWS account reviews, IAM/permission audits, exposed-resource checks, logging and detection gaps, or "audit my AWS". Collects state only, never mutates, and emits findings in the security-advisor finding schema so they report through the security-advisor skill.
---

# AWS Account Audit

Reviews **live account state**. Findings are real principals, resources, and reachable outcomes — not IaC text.

Companion skill: [`security-advisor`](../security-advisor/SKILL.md) owns cadence, severity, verification, and reporting of live-system activity. This skill only collects AWS account state and maps it into that schema.

## Hard safety contract

Non-negotiable, both modes. Violation is a failed run, not a finding.

1. **Read-only.** Call only `Describe*`, `Get*`, `List*`, `Head*`, `Lookup*`, `BatchGet*`, `Search*`, `Simulate*` (dry-run). Never `Create*`, `Update*`, `Put*`, `Delete*`, `Attach*`, `Detach*`, `Associate*`, `Disassociate*`, `Modify*`, `Run*`, `Start*`, `Stop*`, `Terminate*`, `Invoke*`, `Publish*`, `Tag*`, `Untag*`, `Enable*`, `Disable*`, `Assume*`, `Generate*`.
2. **No credential changes.** No `sts:AssumeRole` into other principals, no `iam:CreateAccessKey`, no `sso` refresh writes, no key rotation, no `--profile` switching mid-run.
3. **One account, one profile.** Confirm `AWS_PROFILE` and account ID with the user before phase 1. Never audit an account the user did not name.
4. **Region scope explicit.** Default: regions the user names, else the profile's default region only. Never sweep all regions silently — it multiplies cost and blast radius.
5. **Bounded.** Cap calls per service, cap pages, cap wall clock. Record any cap hit as a coverage gap, never as "clean".
6. **No customer data reads.** `GetObject`, `GetItem`, `Query`, `Scan` on data stores are out of scope. Use metadata/ACL/policy calls only.
7. **Pre-flight lint.** Before executing any collection script, run `node guard-scan.cjs <script>` and stop on `DENY`.
8. **Secrets never land in artifacts.** Record key IDs as `AKIA…(redacted, len=n)`, never secret values, never session tokens, never presigned URLs.

If a decisive fact needs a mutation or a data read, stop and report it as `needs_validation` with a manual plan.

## Modes

- **Guidance mode** (default): answer the question with targeted read-only calls. No output directory, no artifacts, no full sweep.
- **Full scan mode**: only when the user explicitly asks to audit the account or wants report artifacts. Runs all phases, writes the artifact set.

Ambiguous request → ask one question before collecting.

## Setup

Resolve before phase 1:

- **Profile**: from `AWS_PROFILE` or the user's named profile.
- **Account ID**: `sts:GetCallerIdentity`. If it differs from the profile the user named, stop.
- **Regions**: explicit list.
- **Output dir**: `~/aws-account-audit/<account-id>/run-<N>`, outside any repo. Never write into a target repository.
- **Scope ref**: `account:<id>/profile:<name>/regions:<csv>/at:<ISO8601>` — recorded in `run-metadata.json`. There is no commit ref for live state; record `snapshot: true`.

## Phases

Per-phase checks live in [`CHECKS.md`](CHECKS.md). Run in order; each phase records both what was checked and what was skipped.

1. **Identity and boundaries** — caller identity, account, organizations SCPs, permission boundaries present at all.
2. **IAM posture** — root keys/MFA, users with console without MFA, wildcard and `*:*` policies, privilege-escalation paths, unused credentials, trust-policy wildcards.
3. **Network exposure** — security groups open to `0.0.0.0/0` on non-public ports, public S3/block-public-access gaps, public RDS/Redshift/OpenSearch, load balancer schemes, public snapshots/AMIs.
4. **Detection and logging gaps** — CloudTrail (multi-region, validation, delivery), Config, GuardDuty, Security Hub, VPC flow logs, S3 access logs, alarm coverage on root/iam changes.
5. **Encryption and secret handling** — unencrypted volumes/snapshots/queues/topics, KMS key policies allowing cross-account unless intended, secrets in env/user-data/parameters (metadata only).
6. **Compute and runtime** — instance profiles broader than workload, over-permissive ECS/EKS node roles, public Lambda function URLs, IMDSv1 enabled where IMDSv2 is achievable.
7. **Third-party trust** — cross-account role trust without `ExternalId` or condition keys, OIDC providers with wildcard `sub`, resource policies granting `Principal: "*"`.

## Evidence mapping

The finding schema requires `evidence[].file` to be a safe relative path — **no colon**, no backslash, no `~`, no absolute path, no `.`/`..` segment, no trailing dot or space, no empty segment, no Windows device name. A URI scheme is therefore rejected. Use a synthetic relative path:

```
aws-account/<account-id>/<region>/<service>/<resource-type>/<resource-id>.json
```

- Sanitize `<resource-id>`: replace `:` and `/` with `-` (ARN → `arn-aws-iam--role-Admin`). Colon-free is a hard requirement.
- `line` — always `1`; the path is never checked on disk. Put the real locator (API call, policy document path, field) in `evidence[].description`.
- `trace[].file` — same path form. `kind: entrypoint` = reachable principal or exposure path, `propagation` = the hops (role chain, SCP exception, trust), `sink` = resource or action reached.
- `fingerprint` — stable across runs: `<service>:<resource-type>:<resource-id>:<issue-class>`.
- `severity.likelihood.score` / `impact.score` — string enum `informational|low|medium|high|critical`, not a number.
- `severity.overall_severity` — **cannot exceed `impact.score`**. A critical exploit with metadata-only impact is still `medium` overall.
- `confidence.score` — string enum `low|medium|high`.
- `execution.instructions` — array of strings.
- `conditions[].kind` — one of `authentication_level`, `authorization_role`, `user_interaction`, `system_configuration`, `network_routing`, `environmental_dependency`, `data_state`, `timing_dependency`, `third_party_dependency`.
- Top-level `findings.json` is a **bare array**, not `{"findings": [...]}`.

Check your mapping against the known-good file [`example-findings.json`](example-findings.json) before reporting: `findings.json` must match its shape (bare array, safe relative `evidence[].file`, string-enum severities).

Phases 1–7 are `confirmed` only with direct API output in the same run; anything inferred, or blocked by a missing permission, is `needs_validation` with a manual plan.

## Artifacts

Written only in full scan mode, parent/agent writes only:

- `run-metadata.json` — scope ref, profile, account, regions, caps, tool versions.
- `coverage-ledger.json` — per-service: checks run, resources enumerated, permission denials, caps hit.
- `findings.json` — schema-valid, evidence-mapped.
- `REPORT.md`, `NEEDS-VALIDATION.md`.

## Seam into security-advisor

Hand your `findings.json` to the `security-advisor` skill, which owns cadence, severity calibration, NEW/FIXED/PERSISTENT diffing, and the report. Keep its finding schema, severity scale, and template unchanged. If the schema rejects an item, fix the mapping here, never the schema there.

## Never

- Never widen scope to another account or region without explicit approval.
- Never treat a permission denial as a pass.
- Never write into the audited repo, or into the Cloudflare skill's directory.
- Never report a finding whose only evidence is a policy string you did not read in this run.
