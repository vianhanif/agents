---
name: security-advisor
description: Recurring read-only audit of the LIVE production system to find penetration attempts and suspicious or unauthorized activity that already happened — scanning, probing, credential abuse, upload abuse, control-plane changes — with evidence, actor, timeline, and blast radius. Detection and forensics, not preventive code review and not a source-loophole catalogue. Marks each finding NEW / FIXED / PERSISTENT / UNKNOWN against the previous run and defers all remediation and response to the user.
---

# Security Advisor — production activity audit

Recurring read-only audit of what is **actually happening** in the running system. Find penetration
attempts and suspicious/unauthorized activity, prove it with evidence, name the actor and window, and
say whether it succeeded. Then report and stop.

## Orientation — read this first

This skill answers *"did someone get in, or try to?"* in the live system. It is **not** a codebase
vulnerability audit and **not** a "here are loopholes, go fix them" exercise.

| This skill DOES | This skill does NOT |
|---|---|
| Query production logs/APIs for real, timestamped events | Read the repo and list theoretical weaknesses |
| Identify actors (IP, UA, principal, token) and their actions | Propose preventive code changes, hardening plans, or remediation |
| Establish whether suspicious activity **succeeded** | Audit the deploy pipeline or source for security debt |
| Build a timeline and blast radius from evidence | Hunt for bugs that *could* be exploited someday |
| Report, then stop | Change anything, or auto-schedule follow-ups |

Exposure facts (a public bucket, a loose policy) matter **only** as context for whether observed
activity could have succeeded. Report exposure as "surface that was probed / could be read", never as
a standalone "smallest fix" recommendation. Do not produce a prevention backlog.

## Hard rules

1. **Read-only, start to finish.** No AWS mutating call, no `kubectl apply/scale/delete/exec` into
   prod, no `git push`, no MR creation, no config/credential change, no remediation, no block/deny
   action. Anything that changes state is out of scope — even to "stop" an attack.
2. **Explicit `--context` and `--profile` every time.** Contexts/profiles switch externally; never
   trust the default or the ambient credential.
3. **Evidence or it isn't a finding.** Each finding carries a timestamp, the actor (IP / UA / IAM
   principal / token id), the target (endpoint / bucket / key / API), and a quote of the log line or
   the API response. A suspicion without evidence is labelled `hypothesis` with the check that would
   confirm it.
4. **Separate "no activity found" from "evidence not retained".** If a control does not log, absence
   of a line is **not** proof nothing happened. State which controls are blind (e.g. no S3 data
   events, no bucket access logs, no sandbox CloudTrail) so the reader knows what is unknowable.
5. **No secrets in output.** Read tokens from their files; never echo a token, key, credential, or
   session id. Never attach a URL that carries a token.
6. **Unattended run = report only, never act.** The "stop and ask" rule becomes "record and report".
7. **Trend over time.** Label each finding `NEW` / `FIXED` / `PERSISTENT` (with `age_days`) /
   `UNKNOWN` against the previous report in `/Users/pid-user/Documents/work/gitlab/workspace-notes/automation/security-audit/`. Keep only the newest 3 `security-scan-*.md` files and regenerate `overview.html` after each run.
8. **Don't inflate.** A probe that returned 403 is "attempted, blocked". A 200 with a valid object is
   "succeeded". Label every finding with its outcome class (below); never imply a breach you cannot
   show.

## Outcome classes (assign to every finding)

- **attempted-blocked** — a request/probe happened and the system refused it (4xx, authN fail, S3 403).
- **attempted-succeeded** — the action completed and produced a real effect (200 + object written, key
  minted, ACL changed, data returned). This is a penetration.
- **recon** — scanning/enumeration with no state change and no error (e.g. rapid `/` probing, path fuzz).
- **control-plane-change** — an IAM/S3/bucket-policy/trail change recorded in CloudTrail; name the
  principal and whether it was expected.
- **indeterminate** — activity is visible but success cannot be determined because the evidence is not
  retained. State the missing control.
- **exposure-only** — surface exists and was (or could be) reached; no confirmed use. Context, not a
  penetration.

## Environment map

| Thing | Value |
|---|---|
| kubectl prod context | `arn:aws:eks:ap-southeast-3:322814419571:cluster/cluster-production` |
| kubectl sandbox context | `arn:aws:eks:ap-southeast-3:930338548887:cluster/cluster-sandbox-jkt` |
| AWS profiles (verify account at Phase 0) | `production`; sandbox listed as `aus` — confirm with `aws sts get-caller-identity --profile <p>` |
| Region | `ap-southeast-3` |
| Grafana prod (not on 9router gateway) | `http://localhost:3001` via port-forward `svc/grafana 3001:80 -n monitoring` |
| Grafana sandbox | `http://localhost:3000` via same forward on the sandbox context |
| Grafana auth | service-account token from `~/.codex/config.toml` (`mcp_servers.grafana-prod.env`) |
| Loki | datasource **numeric id** (currently `2`); `start`/`end` in **Unix ns**; `now-1h` rejected |
| App service | `consumer-service` (auto, travel, extended warranty, more all submit here) |
| Cross-service hop | only travel price-check → `integration-svc` via `IL_BASE_DOMAIN` |
| Public hosts | `tap-insure.com` (prod), `alpha.tap-insure.com` (sandbox) |
| S3 buckets to watch | `aus-claims-production`, `aus-claims-sandbox`, `consumer-staging`, `eb-upload-sandbox` |
| CloudTrail | prod trail `management-events` (multi-region, no data events); sandbox has **no** trail |
| GuardDuty | **absent** in both accounts |

## Scan sequence

Run phases in order. A failed phase is reported `UNKNOWN` with its reason — never "clean".

Record `SCAN_START` / `SCAN_END` UTC and the window used for each query.

### Phase 0 — Setup

1. Confirm report directory (`/Users/pid-user/Documents/work/gitlab/workspace-notes/automation/security-audit/`) and the newest prior
   `security-scan-*.md` as the compare target.
2. Resolve identities: `aws sts get-caller-identity --profile <p>` for each profile; `kubectl config
   get-contexts`; confirm Grafana forward listening (`lsof -nP -iTCP:3001 -sTCP:LISTEN`). Start a
   port-forward only if missing; stop it before finishing. **Never kill or restart PM2-managed
   port-forwards**, and do not crash-loop a failed forward. The prod audit operator may be denied
   prod read APIs by `force-mfa-policy` (kubectl read-only + sandbox `lookup-events` may still work);
   check Grafana/Loki reachability **once**, record `BLOCKED` with reason if unavailable, and continue
   collecting what remains available — do not fail the run.
3. Pick the window: default 7 d for activity, 24 h for detail. State it.
4. Retention: keep only the newest 3 audit result Markdown files in the report directory. After writing a new report, run `python3 /Users/pid-user/Documents/work/gitlab/workspace-notes/bin/security-audit-overview.py` to prune older reports and regenerate `overview.html`.

### Phase 1 — Application / edge activity (Loki: `app="consumer-service"`)

Goal: who is hitting the app, and is it abuse. If Grafana/Loki is unreachable, mark Phase 1
**BLOCKED** (record the blind spot) and continue with pod log slices from Phase 4 (note their short
retention). Query production Loki (see query lib below) for:

- **Bursts and scanners**: one IP or UA firing many requests across paths; `curl/`, `python-requests`,
  empty/odd UA; path fuzz (`/.env`, `/wp-login`, `/admin`, `/actuator`, `/config.json`).
- **Throttle hits**: application 429s (`with 429 in`) and nginx `limit_req` lines — real users blocked
  by the limiter vs attacker being shed. Confirm the throttle is actually firing, not just quiet.
- **Auth abuse**: repeated `send-otp`, `verify-otp`, login failures, 401/403 clusters from one actor.
- **Upload abuse**: `/api/v1/file/generate-signed-url/`, `/api/v1/file/make-url-public/` request rate,
  source IP/UA, and `identifier`/`file_name`/`content_type` values used. Note: these endpoints are
  **not request-logged** in app logs today — treat their absence as "evidence not retained", not zero
  usage; corroborate from any ingress/ALB log or S3 side if available.
- **Lead-form abuse**: `zoho/create`, notification `send-email` / `send-auto-email` — volume, 4xx/5xx,
  source.
- **5xx spikes** and debug-signature leaks (`Traceback`, `Django Version`, `SECRET_KEY`).

Baseline facts (trend reference, not current truth): 2026-11-24→26 lead endpoints were hit by UA
`curl/8.18.0`; zoho 4×400 / 4×500; travel price-check burst 9 POSTs in 3 s; 429 count 0 before the
throttle work.

### Phase 2 — Cloud control-plane events (CloudTrail, read-only)

Goal: did anyone touch IAM, S3 policy/ACL, trails, or roles, and was it expected.

If prod CloudTrail/GuardDuty/S3/IAM return `AccessDenied` (e.g. explicit deny `force-mfa-policy` on
the audit operator), record those checks as **BLOCKED/UNKNOWN** with the policy reason — never clean,
never retry endlessly, never attempt to change permissions. Still collect: `sts:GetCallerIdentity`,
self `iam:get-user`/`list-mfa-devices`, read-only kubectl (events/deployments/pod logs; `pods/portforward`
and `services/proxy` are actually forbidden even if `auth can-i` says yes), and sandbox profile
`default` `lookup-events` console logins (sandbox has no trail).

- `aws cloudtrail lookup-events` on the prod trail for the window, filtered to write/mutating event
  names: `PutBucketPolicy`, `PutBucketAcl`, `PutObjectAcl`, `DeleteBucketPolicy`,
  `PutPublicAccessBlock`, `CreateAccessKey`, `AttachRolePolicy`, `PutRolePolicy`, `CreateUser`,
  `ConsoleLogin`, `AssumeRole`, `GetSecretValue`. Name principal + source IP + time for each.
- Flag root usage, console logins without MFA, access keys created in-window, and `Deny`/`AccessDenied`
  bursts (someone trying and failing).
- Sandbox has **no** trail → record `evidence not retained` for sandbox control-plane activity.

### Phase 3 — Data-access confirmation (did reads/leaks actually happen?)

Goal: convert "the bucket is public" into "the bucket was read by someone who shouldn't have".

- Check what evidence exists: S3 server access logging (`get-bucket-logging`), CloudTrail data events.
  Prod trail is **management-events only**; if no bucket logging and no data events, then `GetObject`
  reads are **not retained** → `indeterminate`, say so explicitly.
- If any access log exists, enumerate `GET`/`PUT` by requester and key for the window; flag external
  IPs, unusual keys, and PUTs into `aus-claims-production` that don't match the app role.
- If nothing is retained: report the exposure surface (public policy, allowed actions) as
  `exposure-only` with the honest caveat that actual access is unknowable from current evidence.

### Phase 4 — Kubernetes / runtime (read-only)

- `kubectl --context <prod> get events -A --sort-by=.lastTimestamp` — `Exec`, `Create`, `FailedMount`,
  `BackOff`, `OOMKilled`, unexpected pod/secret access.
- Image actually deployed vs tag built (`kubectl get deploy -o jsonpath` image). A drifted image is a
  finding.
- `kubectl auth can-i --list` scope spot-check for over-broad service accounts, if cheap.

### Phase 5 — Correlate and build the timeline

Join actors across Phase 1–4: same IP/source, same minutes, same target. Produce one chronological
timeline of the notable activity. Compute blast radius only for `attempted-succeeded` findings.

## Query library

Loki (never print `$TOK`). Numeric datasource id, ns timestamps, no `now-1h`:

```bash
TOK=$(grep -A5 'mcp_servers.grafana-prod.env' ~/.codex/config.toml | grep GRAFANA_SERVICE_ACCOUNT_TOKEN | cut -d'"' -f2)
LOKI_ID=2   # verify via /api/datasources
END_NS=$(( $(date +%s) * 1000000000 )); START_NS=$(( END_NS - 604800000000000 ))   # 7 d
curl -s -H "Authorization: Bearer $TOK" \
  "http://localhost:3001/api/datasources/proxy/$LOKI_ID/loki/api/v1/query_range" \
  --data-urlencode 'query={app="consumer-service"} |= "with 429"' \
  --data-urlencode "start=$START_NS" --data-urlencode "end=$END_NS" \
  --data-urlencode 'limit=500' | jq -c '.data.result[] | {stream, n:(.values|length)}'
```

Query gotchas learned the hard way — **use exact substrings**:

- Count throttle hits with `|= "with 429"` (DRF log) or nginx `|= "\" 429 "`. A bare `429` matches
  request-ids like `R-DNFFUD5K4294` and inflates counts to thousands.
- 403 noise is dominated by `ELB-HealthChecker/2.0` on `/` — exclude it; those are not abuse.
- Use `|= "with 500"` / `|= "with 400"` for Django request-log lines; `Completed <path> with <code>`.

CloudTrail:

```bash
aws cloudtrail lookup-events --profile production --region ap-southeast-3 \
  --start-time "$SCAN_START" --end-time "$SCAN_END" --max-results 50 \
  --query 'Events[].{t:EventTime,n:EventName,u:Username,ct:CloudTrailEvent}' --output json
```

## Difference vs previous scan

| Previous | Current | Status |
|---|---|---|
| absent | present | **NEW** |
| present | absent (with evidence it stopped) | **FIXED** |
| present | present | **PERSISTENT** (add `age_days`) |
| present | cannot collect | **UNKNOWN** — not FIXED |

Also diff: 429 rate and who triggered it, 5xx, distinct suspicious source IPs/UAs, control-plane
writes, valid-object writes to claims buckets, deployed image tags, and any **regression** (a FIXED
activity reappearing) — call regressions out on their own line.

## Report template

Save to `/Users/pid-user/Documents/work/gitlab/workspace-notes/automation/security-audit/` as `security-scan-{YYYYMMDD-HHMM}.md`
(the weekly automation always uses this path so run N+1 can diff run N). Keep newest 3 reports only; regenerate `overview.html` via `python3 /Users/pid-user/Documents/work/gitlab/workspace-notes/bin/security-audit-overview.py`.

```markdown
# Production activity audit — {SCAN_START} → {SCAN_END} UTC

Window: Activity {7d} · Detail {24h}
Compare target: {previous report or "baseline 2026-11-24→26"}
AWS profiles: {name}→{account}   Contexts: prod {..} sandbox {..}   Grafana: prod {up|down}
Scope: live production activity (detection/forensics). Not a code review. No remediation attempted.

## Verdict
- attempted-succeeded: n   control-plane-change: n   attempted-blocked: n   recon: n   indeterminate: n   exposure-only: n
- NEW: n   FIXED: n   PERSISTENT: n   UNKNOWN: n
- One sentence: is there evidence of a successful penetration in this window? (yes/no/indeterminate + why)

## Noteworthy activity (timeline, oldest→newest)
| time UTC | actor (IP / UA / principal) | target | outcome | finding |

## Findings
### {id} — {CLASS} — {title} — {NEW|FIXED|PERSISTENT(age)|UNKNOWN}
- Actor: {IP / UA / IAM principal / key id}
- Target: {endpoint / bucket / key / API}
- Window: {first seen} → {last seen}
- Evidence: {log line + ts | request+status+body | CloudTrail event JSON}
- What happened: {1–2 sentences, outcome class explicit}
- Blast radius / data at risk: {only if attempted-succeeded; else "none confirmed"}
- Confidence: {high|medium|low — and why}

## What changed since last scan
- Throttle: 429s {prev}→{now}; top source {..}
- 5xx / 4xx: {prev}→{now}
- Suspicious sources: {new IPs/UAs vs prev}
- Control-plane: {writes in window}
- Claims-bucket writes: {count, external?}
- Deployed image: {tag}
- Regressions: {list or none}

## Blind spots (evidence not retained)
- {control}: {reason}  → what this makes unknowable this run

## Exposure context (observed surface only — no fix plan here)
- {bucket/policy/endpoint}: {what is exposed, whether current evidence shows it was used}

## Recommended next actions (NOT executed — for the user to decide)
1. {investigate/contain/decide} — owner {..}
```

## Never do

- Any AWS mutating call, `kubectl apply/scale/delete/exec` into prod, `git push`, MR creation,
  block/deny, credential rotation, or "cleanup".
- Turn the report into a prevention backlog or a source-loophole list — describe activity, not fixes.
- Claim a breach from a 403, or from a public policy with no access evidence.
- Call a blind control "clean"; label it `indeterminate` / `evidence not retained`.
- Report a missing log line as proof nothing happened.
- Print, copy, or URL-embed a token, key, or credential — including `GRAFANA_SERVICE_ACCOUNT_TOKEN`
  and any `*_TOKEN`, `*_KEY`, or password.
- Change the report path/retention/output format on your own initiative; follow the configured path and keep-last-3 + overview rule.
- Treat a failed phase (Grafana down, Loki unreachable, AWS profile missing, prod API AccessDenied / `force-mfa-policy`, port-forward down) as "clean". Record it as UNKNOWN/BLOCKED with its reason; when prod APIs are denied, mark prior findings UNKNOWN (not clean/FIXED) and state the penetration verdict as indeterminate unless the narrow evidence actually shows a successful penetration. Report must explicitly note when CloudTrail/GuardDuty/S3/IAM checks are blocked so the operator knows.
