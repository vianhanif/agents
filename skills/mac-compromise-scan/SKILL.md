---
name: mac-compromise-scan
description: Read-only forensic scan of a macOS machine for leaked credentials, infostealer traces, and persistence. Use when the user says "scan this Mac", "check my Mac for malware", "suspect credential theft", "find leaked AWS key on Mac", or asks to investigate a compromised workstation.
---

# Mac Compromise Scan

Endpoint forensics for one macOS machine. **Read-only first.** Never mutate, clean, kill, or uninstall without explicit approval.

## Pre-flight (HARD GATE)

Before any work tool call, confirm with the user:

1. **Target Mac**: this machine or remote? Who owns it? Is it company-managed?
2. **Scope/reason**: which credential, incident, or time window?
3. **Output location**: restricted local dir (default `~/mac-compromise-scan/run-<YYYYMMDD-HHMMSS>/`), outside shared folders/repos.
4. **Inline vs delegate**: confirm per `AGENTS.md` delegation gate (3+ steps → delegate unless user says inline).

If company-managed and MDM/EDR exists (Jamf, Kandji, CrowdStrike, SentinelOne, Fleet/osquery, Velociraptor), recommend an IT/security live-response scan first. Do not bypass MDM controls.

## Safety contract

- **Read-only.** No `rm`, `mv`, `chmod`, `kill`, `launchctl unload`, `defaults write`, `security delete-*`, or cleanup.
- **No secret dumps.** Never print secret values, Keychain passwords, tokens, or full credentials. Output redacted key IDs and file paths only. Do not run `security dump-keychain`. Redact history/log excerpts before sharing.
- **No upload.** Nothing leaves the machine. No browser upload, cloud sync, or pasting output into chat/docs without redaction.
- **Preserve evidence.** Record path, size, mtime, SHA-256 for hits. Copy only with approval.
- **Preserve volatility.** No reboot; do not clear `/tmp`, `/var/tmp`, shell histories, or logs.
- **No hit ≠ clean.** Infostealers self-delete; secrets may live only in Keychain, browser encrypted storage, memory, chat, CI, or another device.
- **No remediation.** Rotation, isolation, rebuild, and cleanup require explicit user go-ahead.

## Setup

- Full Disk Access for Terminal: `System Settings → Privacy & Security → Full Disk Access`.
- Admin account recommended.
- `OUT=~/mac-compromise-scan/run-$(date +%Y%m%d-%H%M%S); mkdir -p "$OUT"`.
- Record machine metadata: `sw_vers`, `uname -a`, `whoami`, scan timestamp, current uptime.

## Workflow

### 0. System baseline

```bash
{
  echo "=== SYSTEM INFO ==="; sw_vers; uname -a; uptime; whoami; date
  echo "=== LOGGED IN USERS & RECENT LOGINS ==="; who; last -20
} > "$OUT/00_system_baseline.txt" 2>&1
```

### 1. Fast triage

Run in parallel where possible. Replace `<KEY_ID>` with the suspected key ID or skip if unknown.

```bash
# Spotlight
mdfind -literal '<KEY_ID>' | tee "$OUT/spotlight.txt"

# Likely credential/stealer paths
sudo rg -uuu -a -l --no-messages '<KEY_ID>' \
  ~/.aws ~/.ssh ~/.config ~/.docker ~/.kube ~/.gnupg \
  ~/Library/Application\ Support ~/Library/Caches ~/Library/Preferences \
  ~/Library/Containers ~/Downloads ~/Desktop ~/Documents \
  /private/tmp /private/var/tmp /private/var/folders \
  /Library/LaunchAgents /Library/LaunchDaemons 2>/dev/null | tee "$OUT/key-targeted.txt"
```

Broader AWS/secret pattern search (paths only, never content):
```bash
sudo rg -uuu -l --no-messages 'AKIA[0-9A-Z]{16}|aws_secret_access_key|AWS_SECRET_ACCESS_KEY' \
  ~/.aws ~/.ssh ~/.config ~/.docker ~/.kube ~/Library ~/Downloads ~/Desktop ~/Documents \
  /private/tmp /private/var/tmp /private/var/folders 2>/dev/null | tee "$OUT/aws-pattern-paths.txt"
```

Inspect metadata, not secrets:
```bash
ls -la ~/.aws ~/.ssh ~/.docker ~/.kube ~/.config 2>/dev/null | tee "$OUT/cred-dir-listings.txt"
ls -la ~/.zsh_history ~/.bash_history ~/.git-credentials ~/.netrc ~/.npmrc 2>/dev/null
```

Secret-store metadata sweep (no content):
```bash
for target in "$HOME/.ssh" "$HOME/.aws" "$HOME/.gcp" "$HOME/.kube" "$HOME/.docker" "$HOME/.gnupg" \
  "$HOME/.npmrc" "$HOME/.pypirc" "$HOME/.netrc" "$HOME/.git-credentials" "$HOME/Library/Keychains" \
  "$HOME/Library/Application Support/Google/Chrome/Default/Login Data" \
  "$HOME/Library/Application Support/BraveSoftware/Brave-Browser/Default/Login Data"; do
  [ -e "$target" ] && stat -f "PATH: %N | SIZE: %z | ATIME: %Sa | MTIME: %Sm | CTIME: %Sc" -t "%Y-%m-%d %H:%M:%S" "$target"
done | tee "$OUT/secret-store-metadata.txt"

find "$HOME" -maxdepth 4 \( -name ".env*" -o -name "*.pem" -o -name "*.key" -o -name "*credentials*" -o -name "*secret*" \) -mtime -14 \
  -exec stat -f "%Sm | %N" -t "%Y-%m-%d %H:%M:%S" {} + 2>/dev/null | tee "$OUT/recent-secret-files.txt"
find /tmp /var/tmp -maxdepth 3 -ls 2>/dev/null | tee "$OUT/tmp-staging.txt"
```

### 2. Snapshot + full read-only scan (optional, heavier)

```bash
tmutil localsnapshot
tmutil listlocalsnapshots /
```

Mount the snapshot read-only, then scan the mount, excluding `/System` and network/cloud mount noise:
```bash
sudo rg -uuu -a -l --no-messages '<KEY_ID>' <SNAPSHOT_MOUNT>/Users <SNAPSHOT_MOUNT>/Library \
  <SNAPSHOT_MOUNT>/Applications <SNAPSHOT_MOUNT>/private/tmp \
  <SNAPSHOT_MOUNT>/private/var/tmp <SNAPSHOT_MOUNT>/private/var/folders 2>/dev/null \
  | tee "$OUT/key-full.txt"
```

If no snapshot, scan live paths in background under `tmux`/`screen`; expect time. Do not scan `/System`.

### 3. Persistence and malware signals

```bash
launchctl list | tee "$OUT/launchctl-list.txt"
ls -la ~/Library/LaunchAgents /Library/LaunchAgents /Library/LaunchDaemons 2>/dev/null | tee "$OUT/launch-items.txt"
sudo sfltool dumpbtm > "$OUT/background-task-items.txt" 2>&1
systemextensionsctl list | tee "$OUT/system-extensions.txt"
sudo profiles list -all > "$OUT/config-profiles.txt" 2>&1
spctl --status | tee "$OUT/gatekeeper.txt"
pkgutil --pkgs | tail -100 > "$OUT/installed-pkgs-tail.txt"
```

TCC permissions and quarantine (privacy/FDA/Accessibility/Screen Recording signals):
```bash
# macOS splits TCC into two DBs: system (/Library/Application Support/com.apple.TCC/TCC.db,
# root:wheel mode 644 — world-readable) and per-user (~/Library/Application Support/com.apple.TCC/TCC.db).
# The per-user DB is created lazily on the first per-user TCC decision. Its absence is expected
# ENOENT on a fresh/uninitialized profile — treat as N/A (success), NOT a permission error and
# NOT missing Full Disk Access. Only a present-but-unreadable DB is a permission/FDA gap.
TCC_USER_DB="$HOME/Library/Application Support/com.apple.TCC/TCC.db"
if [ ! -e "$TCC_USER_DB" ]; then
  echo "STATUS: ABSENT — ENOENT (user TCC.db not created; fresh/uninitialized profile; created on first per-user TCC decision). Not a permission error." > "$OUT/tcc-user.txt"
elif [ ! -r "$TCC_USER_DB" ]; then
  echo "STATUS: PRESENT but UNREADABLE — permission/FDA denial ($TCC_USER_DB)." > "$OUT/tcc-user.txt"
else
  sqlite3 "$TCC_USER_DB" \
    "SELECT service, client, auth_value, datetime(last_modified,'unixepoch') FROM access;" \
    > "$OUT/tcc-user.txt" 2>/dev/null
fi
# System TCC DB: world-readable (root:wheel 644); sudo only if unreadable. Run only with
# explicit user approval / elevated handoff and record in report.
# sudo sqlite3 "/Library/Application Support/com.apple.TCC/TCC.db" \
#   "SELECT service, client, auth_value, datetime(last_modified,'unixepoch') FROM access;" \
#   > "$OUT/tcc-system.txt" 2>/dev/null

sqlite3 ~/Library/Preferences/com.apple.LaunchServices.QuarantineEventsV2 \
  "select datetime(LSQuarantineTimeStamp+978307200,'unixepoch'), LSQuarantineAgentName, LSQuarantineDataURLString from LSQuarantineEvent order by LSQuarantineTimeStamp desc limit 100;" \
  | tee "$OUT/quarantine.txt"
```

Browsers/extensions (paths + metadata only):
```bash
ls -la ~/Downloads | tee "$OUT/downloads-listing.txt"
```

Unified logs (exfil/staging/remote-access; logs may contain sensitive args — redact before sharing):
```bash
log show --last 7d --predicate 'process == "security" OR (subsystem == "com.apple.securityd" AND eventMessage CONTAINS[c] "dump")' --info > "$OUT/unified-keychain.txt" 2>&1
log show --last 7d --predicate 'process IN {"curl","scp","sftp","rsync","osascript","ditto","zip","tar","nc"}' --info > "$OUT/unified-exfil-tools.txt" 2>&1
log show --last 7d --predicate 'process IN {"sshd","screensharingd","ARDAgent"}' --info > "$OUT/unified-remote-access.txt" 2>&1
log show --last 30d --style compact --predicate \
  'process == "sudo" OR eventMessage CONTAINS[c] "xprotect" OR eventMessage CONTAINS[c] "malware"' \
  > "$OUT/security-log.txt" 2>&1
ls -la /Library/Logs ~/Library/Logs /var/log/install.log 2>/dev/null | tee "$OUT/log-dir-listing.txt"
```

Running state:
```bash
ps auxww > "$OUT/processes.txt"
sudo lsof -nP -iTCP -sTCP:ESTABLISHED > "$OUT/established-connections.txt" 2>&1
```

### 4. Shell/SSH indicators (redacted)

```bash
# History: matching lines redacted/truncated; never keep raw secret-bearing command args.
for h in ~/.zsh_history ~/.bash_history ~/.sh_history; do
  [ -f "$h" ] || continue
  echo "=== $h ==="
  grep -Ein "(curl|wget|scp|sftp|nc|base64|security |find-generic-password|tar |zip |ditto|ssh|pbcopy|osascript|webhook|ngrok|pastebin|transfer\.sh|discord\.com/api/webhooks|api\.telegram\.org)" "$h" \
    | sed -E 's/(https?:\/\/[^[:space:]]+)/[URL-REDACTED]/g; s/([A-Za-z0-9_\-]{24,})/[TOKEN-REDACTED]/g' \
    | cut -c1-240
done > "$OUT/shell-history-hits.redacted.txt" 2>&1

# SSH: metadata/fingerprints/counts only; never dump key/host file contents.
for f in ~/.ssh/authorized_keys ~/.ssh/config ~/.ssh/known_hosts; do
  [ -f "$f" ] && { echo "=== $f ==="; echo "lines=$(wc -l < "$f" | tr -d ' ')"; ssh-keygen -lf "$f" 2>/dev/null || true; }
done > "$OUT/ssh-metadata.txt" 2>&1
```

### 5. IDE/browser extension audit

```bash
{
  echo "=== IDE EXTENSIONS (VS CODE, CURSOR, WINDSURF, ZED) ==="
  for ext_dir in \
    "$HOME/.vscode/extensions" \
    "$HOME/.cursor/extensions" \
    "$HOME/.windsurf/extensions" \
    "$HOME/Library/Application Support/Zed/extensions/installed"
  do
    if [ -d "$ext_dir" ]; then
      echo "--- Directory: $ext_dir ---"
      find "$ext_dir" -maxdepth 1 -mindepth 1 -exec stat -f "MODIFIED: %Sm | EXT: %N" -t "%Y-%m-%d %H:%M:%S" {} + 2>/dev/null | sort -r
    fi
  done

  echo "=== CHROMIUM-BASED BROWSER EXTENSIONS ==="
  for browser_ext in \
    "$HOME/Library/Application Support/Google/Chrome/Default/Extensions" \
    "$HOME/Library/Application Support/BraveSoftware/Brave-Browser/Default/Extensions" \
    "$HOME/Library/Application Support/Arc/User Data/Default/Extensions" \
    "$HOME/Library/Application Support/Microsoft Edge/Default/Extensions"
  do
    if [ -d "$browser_ext" ]; then
      echo "--- Browser Extensions: $browser_ext ---"
      find "$browser_ext" -name "manifest.json" -maxdepth 3 2>/dev/null | while read -r manifest; do
        mod_time=$(stat -f "%Sm" -t "%Y-%m-%d %H:%M:%S" "$manifest")
        ext_id=$(echo "$manifest" | awk -F'/Extensions/' '{print $2}' | cut -d'/' -f1)
        ext_name=$(python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print(d.get("name","unknown"), "| perms:", d.get("permissions",[]), "| hosts:", d.get("host_permissions",[]))' "$manifest" 2>/dev/null)
        echo "MODIFIED: $mod_time | ID: $ext_id | $ext_name"
      done | sort -r
    fi
  done

  echo "=== SAFARI & FIREFOX EXTENSIONS (TARGETED FIELDS) ==="
  ls -la "$HOME/Library/Containers/com.apple.Safari/Data/Library/Safari/AppExtensions" 2>/dev/null
  find "$HOME/Library/Application Support/Firefox/Profiles" -name "extensions.json" -maxdepth 4 2>/dev/null | while read -r f; do
    echo "--- $f ---"
    python3 - "$f" <<'PY' 2>/dev/null
import json,sys
d=json.load(open(sys.argv[1]))
for a in d.get('addons',[]):
    print('|'.join(str(a.get(k,'')) for k in ('id','name','version','installDate','updateDate','sourceURI')))
PY
  done
} > "$OUT/extensions-audit.txt" 2>&1
```

### 6. Timeline correlator (best-effort)

Merge timestamps across collected metadata/logs. Clock skew possible; treat as lead, not proof.

```bash
python3 - "$OUT" <<'PY'
import os, re, sys
from datetime import datetime
out_dir = sys.argv[1]
events = []

def add(ts_str, source, actor, detail):
    for fmt in ("%Y-%m-%d %H:%M:%S", "%Y-%m-%dT%H:%M:%S"):
        try:
            dt = datetime.strptime(ts_str[:19], fmt)
            events.append({"dt": dt, "ts": dt.strftime("%Y-%m-%d %H:%M:%S"), "source": source, "actor": actor, "detail": detail[:180]})
            return
        except ValueError:
            pass

def lines(name):
    p = os.path.join(out_dir, name)
    return open(p, errors="ignore") if os.path.exists(p) else []

for line in lines("tcc-user.txt"):
    parts = line.strip().split("|")
    if len(parts) == 4 and re.match(r"\d{4}-\d{2}-\d{2}", parts[3].strip()):
        add(parts[3].strip(), "TCC_DB", parts[1].strip(), f"Service={parts[0].strip()} Auth={parts[2].strip()}")

for line in lines("quarantine.txt"):
    parts = line.strip().split("|")
    if len(parts) >= 2 and re.match(r"\d{4}-\d{2}-\d{2}", parts[0].strip()):
        add(parts[0].strip(), "QUARANTINE", parts[1].strip(), " | ".join(p.strip() for p in parts[2:]))

for name, source in [("unified-keychain.txt","UNIFIED_LOG"),("unified-exfil-tools.txt","UNIFIED_LOG"),("unified-remote-access.txt","UNIFIED_LOG"),("security-log.txt","UNIFIED_LOG")]:
    for line in lines(name):
        m = re.match(r"^(\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2})\.\d+[+-]\d+\s+\S+\s+(\S+)\[(\d+)\]:\s+(.*)", line)
        if m:
            add(m.group(1), source, f"{m.group(2)}[{m.group(3)}]", m.group(4))

for line in lines("secret-store-metadata.txt"):
    m = re.search(r"PATH:\s*(.*?)\s*\|\s*SIZE:.*?\|\s*ATIME:\s*(\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2})\s*\|\s*MTIME:\s*(\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2})", line)
    if m:
        add(m.group(2), "SECRET_ATIME", "filesystem", f"Accessed: {m.group(1)}")
        add(m.group(3), "SECRET_MTIME", "filesystem", f"Modified: {m.group(1)}")

for line in lines("recent-secret-files.txt"):
    m = re.match(r"^(\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2})\s*\|\s*(.*)", line)
    if m:
        add(m.group(1), "ENV_KEY_MTIME", "filesystem", f"Modified: {m.group(2)}")

for line in lines("extensions-audit.txt"):
    m = re.match(r"^MODIFIED:\s*(\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2})\s*\|\s*(.*)", line)
    if m:
        add(m.group(1), "EXTENSION_INSTALL", "IDE/Browser", m.group(2))

events.sort(key=lambda x: x["dt"])
report = os.path.join(out_dir, "07_correlated_timeline.txt")
high = {"SECRET_ATIME","SECRET_MTIME","ENV_KEY_MTIME","UNIFIED_LOG","EXTENSION_INSTALL","TCC_DB","QUARANTINE"}
with open(report, "w") as out:
    out.write(f"=== CORRELATED FORENSIC TIMELINE ({len(events)} EVENTS) ===\n\n")
    out.write("=== HIGH-CORRELATION CLUSTERS (EVENTS WITHIN 15 MINS ACROSS SOURCES) ===\n")
    for i, ev in enumerate(events):
        if ev["source"] not in high:
            continue
        window = [e for j,e in enumerate(events) if i!=j and abs((e["dt"]-ev["dt"]).total_seconds()) <= 900 and e["source"] != ev["source"]]
        if window:
            out.write(f"[CLUSTER] {ev['ts']} | {ev['source']} | {ev['actor']} | {ev['detail']}\n")
            for w in window[:5]:
                out.write(f"   -> Related ({w['ts']}): [{w['source']}] {w['actor']} - {w['detail']}\n")
    out.write("\n=== FULL CHRONOLOGICAL TIMELINE ===\n")
    for ev in events:
        out.write(f"{ev['ts']} | {ev['source']:<17} | {ev['actor']:<25} | {ev['detail']}\n")
print(f"Correlation complete: {report} ({len(events)} events indexed)")
PY
```

### 7. Tool-assisted checks (with user approval to install)

Prefer existing EDR/MDM. If standalone tools approved:

```bash
brew install --cask knockknock blockblock lulu
```
- **KnockKnock** — persistence and unsigned items.
- **BlockBlock** — new persistence monitoring.
- **LuLu** — outbound network visibility/control.
- **Malwarebytes** — full scan.
- **osquery / Velociraptor** — structured forensic queries.

Optional Jamf Aftermath (only if already installed AND user explicitly approves sudo; do not run automatically):
```bash
# if command -v aftermath >/dev/null 2>&1; then
#   sudo aftermath -o "$OUT/aftermath_collection" --pretty
# fi
```

Do not install packages or run sudo collectors without confirming with the user first.

## Evidence handling

For each hit:
- Path, size, mtime, SHA-256 (`shasum -a 256 <file>`).
- Redacted context only (e.g. `AKIA…redacted…`, line number, surrounding field name).
- Preserve original file; do not delete to "clean".
- If the hit is a live credential, assume compromise and recommend rotation after confirming scope.

## Report template

Write `$OUT/REPORT.md`:

1. **Scope** — host, user, scan window, reason, access level, snapshot used.
2. **Executive verdict** — `Clean` | `Suspicious Activity Detected` | `Confirmed Indicators of Compromise` (confidence + why).
3. **High-correlation clusters & timeline** — `[YYYY-MM-DD HH:MM:SS] | [Source] | [User/PID/Extension] | [Action & Target/Path/Destination]` (from `07_correlated_timeline.txt`).
4. **Credential hits** — redacted key ID, paths, timestamps, hashes.
5. **Persistence/configuration findings** — launch items, extensions, profiles, unsigned agents.
6. **Downloads/quarantine findings** — suspicious files and sources.
7. **Network/process findings** — suspicious established connections or processes.
8. **Negative findings** — checks run with no hits.
9. **Limits** — no hit ≠ clean; Keychain/browser encrypted stores/memory/chat/CI/other devices not fully covered; snapshot age; inaccessible paths; logs/history may contain sensitive args (redact before sharing).
10. **Recommended next steps** — rotation, isolation, rebuild, further forensics; explicitly mark as deferred and not executed.

Reply to the user with concise findings, redacted evidence, and the report path.

## Post-Scan Proceeding Steps (DIRECTIVE)

Execute/offer these steps **after** the read-only workflow (0–7) completes and `$OUT` is populated. Steps are ordered, conditional, and idempotent. Each step records its outcome in `$OUT/REPORT.md` (Recommended next steps / Limits). **Nothing in this section mutates the host or exports data unless the step explicitly says so and the user approves.** Any candidate action is logged as `DEFERRED` until approved.

### Parameters

Resolve at pre-flight; reuse as `$OUT`, `$WINDOW`, etc.

| Param | Meaning | Default |
|---|---|---|
| `TARGET_MAC` | Host to scan (local, or remote via handoff) | this machine |
| `SCOPE_REASON` | Trigger: credential leak, incident ticket, suspected infostealer | asked |
| `WINDOW` | Lookback window for logs / mtime filters | `4d` (logs), `-14` days (secret mtime) |
| `OUT` | Restricted output dir, outside repos/shared dirs | `~/mac-compromise-scan/run-$(date +%Y%m%d-%H%M%S)` |
| `ACCESS` | `user` \| `sudo` \| `sudo+FDA` | detected, not assumed |
| `SNAPSHOT` | `yes` \| `no` (APFS local snapshot for step 2) | `no` unless disk/time permits |
| `DELEGATION` | `single` \| `split A/B/C` (see Reusability Notes) | per `AGENTS.md` gate |

### Step 1 — Verify credential exposure origin

- **Trigger**: any credential/secret hit (key ID, private key, token file, `.env*`, `secrets.*`, OAuth client_secret, DB with tokens) in step 1 or 4 outputs.
- **How**: for each hit path, collect `stat -f "%Sm | %Sc | %N"` (mtime/ctime), then correlate against (a) shell history entries around that timestamp (`unified` / redacted history hits), (b) vendor tool logs (e.g. `gcloud`, cloud CLI, IDE/password manager) and browser download timestamps, (c) surrounding `[CLUSTER]` lines in `07_correlated_timeline.txt`.
- **Pass**: mtime/ctime + actor match a known user action (manual copy, tool download, script run) — classify as user-originated exposure; record in report.
- **Fail**: edit/create unexplained (e.g. file changed without a matching user session/command, or `.bak`/duplicate artifacts) — flag `Suspicious`, continue to Steps 2/3/5.
- **Approval**: none (read-only metadata/history).

### Step 2 — Attribute unexplained process / keychain / log spikes

- **Trigger**: anomalous counts in unified logs or process snapshots (e.g. burst of `security`, `keychain`, `tccd`, or exfil-tool lines; PIDs not tied to a known app).
- **How**: attribute by parent process — take a live snapshot (`ps -axo pid,ppid,lstart,comm | tee "$OUT/ps-attribution.txt"`), and for historical PIDs use `log show --last "$WINDOW" --predicate 'processID == <PID> OR process == "security"' --info | tee "$OUT/security-attribution.txt"`, plus `launchctl procinfo <PID>` (sudo) or `sudo lsof -p <PID>` if PID still alive. Cross-check the attributed tool/binary path, signing (`codesign -dv --verbose=2 <bin>`), and its launch item/extension entry. If `log show` lacks parent attribution, consult available Endpoint Security/EDR telemetry (`eslogger`/EDR console, if installed) for `exec`/`open`/keychain events — never enable new telemetry or install tools without approval.
- **Pass**: bulk of lines/PIDs attribute to one known user-facing tool (Keychain Access, IDE, browser, `opencode`, updater) with matching timeline.
- **Fail**: unattributed, scripted-looking, or non-user-context bursts → mark `Suspicious`/`Confirmed IOC` per evidence and go to Step 4.
- **Approval**: none for read-only `ps`/`log`; **user approval** for sudo `lsof`/`procinfo`.

### Step 3 — Re-run with elevated access (close privileged gaps)

- **Trigger**: any skipped/failed privileged check: `sudo -n` auth failure, unreadable TCC DB / `QuarantineEventsV2` (`unable to open database file`), `sfltool dumpbtm`/`profiles list -all` errors, `/private/var/folders` not scanned.
- **Note (TCC absence ≠ failure)**: if the per-user TCC DB does not exist (`$HOME/Library/Application Support/com.apple.TCC` absent), that is expected ENOENT on a fresh/uninitialized profile (created on first per-user TCC decision) — record as OK / N/A, do **not** mark failure or diagnose missing FDA, and do not re-run just for user TCC. The system TCC DB at `/Library/Application Support/com.apple.TCC/TCC.db` is world-readable (root:wheel 644); it is the one to query for TCC grants. In the elevated script, check `[ -e "$TCC_USER_DB" ]` first: absent → write an `ABSENT — ENOENT ... Not a permission error` status line to `tcc-user.txt` and log OK/N/A; only a present-but-unreadable DB (or SQLite error) is a permission/FDA gap.
- **How**: re-run with sudo/FDA only the gapped checks: `/Library` and root-owned paths, TCC-protected stores (user + system TCC DB, see workflow §3), BTM (`sudo sfltool dumpbtm`), configuration profiles (`sudo profiles list -all`), and the quarantine database (`~/Library/Preferences/com.apple.LaunchServices.QuarantineEventsV2`); investigate `security` spike parent process with `log show`/Endpoint Security telemetry if available; also `sudo rg ... /private/var/folders`. Confirm Full Disk Access is granted to the terminal (or the user runs the command interactively).
- **Pass**: gaps closed and outputs saved to `$OUT` with a new timestamped suffix; update report limits.
- **Default when sudo/FDA unavailable — user-run script handoff**: if the agent cannot prompt for a sudo password or FDA is missing, do **not** retry silently or escalate. Generate:
  1. `$OUT/elevated_collect.sh` (`chmod +x` optional) — self-contained, read-only, asks `sudo -v` interactively in the user's own terminal, `mkdir -p "$OUT/elevated"`, runs only the gapped read-only collectors: `/Library` + root-owned path secret-pattern scan (paths only); user + system TCC DB query (`sudo sqlite3 "/Library/Application Support/com.apple.TCC/TCC.db" ...`; for the per-user TCC DB check existence first — absent = expected ENOENT on fresh profile → write an `ABSENT — ENOENT ... Not a permission error` status line and log OK/N/A, not failure; query only if present, present-but-unreadable = permission/FDA gap); `sudo sfltool dumpbtm`; `sudo profiles list -all`; quarantine DB (user FDA-dependent); targeted `/private/var/folders` scan (`sudo rg -uuu -l ...`); `security` spike parent attribution via focused `log show` + detection check (`command -v eslogger`, EDR presence — do **not** install/enable); `who`/`last`/`ps` snapshot. Never prints secret values, never mutates state, redacts obvious secrets in excerpts where feasible (same sed redaction as §4). Writes each output to `$OUT/elevated/<name>.txt`.
  2. `$OUT/README_ELEVATED.md` — short instructions: what the script does (read-only), the exact command `bash "$OUT/elevated_collect.sh"`, expected runtime, output dir, and the redaction rule.
  3. User runs `bash "$OUT/elevated_collect.sh"` in their terminal. On completion the agent imports/verifies `$OUT/elevated/` (files present, non-empty, expected names), correlates into the timeline, and updates `REPORT.md` Limits/verdict.
  4. **Secret handling rule**: user never pastes raw secret-bearing output; outputs stay in the local restricted `$OUT/elevated/` dir; if the agent must receive output, user/agent redacts first.
  5. Approval gate still applies; script handoff is the **default** when sudo/FDA is unavailable.
- **Fallback (if user declines/unable to run script)**: list each unclosed gap verbatim in `REPORT.md` → Limits, state that verdict confidence is reduced, and optionally schedule user-assisted rerun.
- **Approval**: **required** per command or as one explicit sudo/FDA batch; never prompt for secrets.

### Step 4 — Escalate to MDM/EDR / IT security

- **Trigger**: (a) `TARGET_MAC` is company-managed (MDM/EDR present per pre-flight), OR (b) any evidence of live compromise / `Suspicious` or `Confirmed IOC` verdict (unattributed persistence, unexpected remote access, exfil-tool burst, credential theft indicators).
- **How**: stop host-side changes; prepare redacted handoff summary (verdict, timeline clusters, hashes/paths, unclosed gaps) and route to IT/security live-response (Jamf/Kandji/CrowdStrike/SentinelOne/Fleet/Velociraptor owner). Do not bypass MDM controls or upload evidence without approval.
- **Pass**: escalation acknowledged / owner assigned; record ticket or contact reference (no secrets) in report.
- **Fail**: no MDM/EDR or no owner → record as organizational gap in report.
- **Approval**: **required** before sharing any report/evidence off-machine; redact per Safety contract.

### Step 5 — Rotate exposed credentials

- **Trigger**: any hit that is or was a live credential (key IDs, AWS/GCP/Bearer tokens, OAuth client secrets, SSH private keys, `.ovpn`/VPN configs, embedded secrets in configs/DBs, API keys in dotfiles/history).
- **How**: enumerate from hits what must be rotated (service, credential type, path, expiry/scope if visible) — **never print values**. Produce a rotation checklist in `REPORT.md`. Advise moving keys out of `~/Downloads`-style locations into Keychain/secure store, and note downstream revocation side effects.
- **Pass**: user confirms each credential rotated/revoked and moved (skill only records; does not rotate).
- **Status**: **DEFERRED — NOT executed by skill.** Skill never rotates, deletes, or moves creds.
- **Approval**: **explicit user approval required** before any action on the host; rotation itself is executed by the user/owner, not the read-only skill.

### Step 6 — Optional depth pass

- **Trigger**: user requests broader confidence or a clean result needs validation.
- **How**: longer `WINDOW` re-scan, snapshot-based full scan (`SNAPSHOT=yes`, step 2), or approved step-7 tooling; write to a new timestamped `$OUT`.
- **Pass**: no new correlations or gaps materially closed.
- **Approval**: **required** for installs/sudo/new snapshots.

### Step 7 — Finalize report and verdict

- **Trigger**: always, at end of run (after applicable steps 1–6).
- **How**: complete `$OUT/REPORT.md` (see Report template), fill Limits with every unclosed gap and deferred step, then assign verdict.
- **Verdict rules**:
  - `Clean` — no compromise indicators: no unexplained persistence, process/log anomaly, remote-access/exfil pattern, or confirmed IOC; required checks completed or gaps non-material. Credential-hygiene exposures (plaintext secrets, over-permissive files, secret embedded in config) are reported as hygiene findings and do NOT by themselves make the verdict `Suspicious`.
  - `Suspicious Activity Detected` — artifact or anomaly that cannot be attributed to user/tooling (unattributed spike/secret-file edit, unknown persistence, truncated coverage on key paths) without confirmed malicious indicator.
  - `Confirmed Indicators of Compromise` — confirmed malicious IOC: known-bad hash/domain/path, unauthorized persistence with non-user attribution, credential exfil/dump evidence, unauthorized remote access, or leaked live credentials with evidence of use.
- **Confidence definition** (state with every verdict): certainty in the verdict given the evidence actually collected — **not** severity or risk.
  - `High` — direct corroborating evidence, material checks complete.
  - `Medium` — strong evidence, but key gaps remain (sudo/FDA unavailable, truncated logs, incomplete attribution).
  - `Low` — sparse/weak evidence; verdict provisional.
  - State missing coverage (sudo/FDA gaps, truncated logs, no snapshot) alongside verdict. **No hit ≠ clean.**
- **Pass**: report contains all 10 template sections, redacted evidence, explicit DEFERRED list, and path; reply to user with concise findings + report path.
- **Approval**: none to write `$OUT/REPORT.md`; **required** to share/remediate.

## Reusability Notes

Portable by design — no personal paths, hostnames, or credentials live in the workflow.

- **Prerequisites**: macOS with `rg`, `python3`, `sqlite3`, `log`, `tmutil` (optional snapshot). Full Disk Access (`System Settings → Privacy & Security → Full Disk Access`) and admin/sudo for BTM, profiles, system TCC, `/private/var/folders`, root paths. Without sudo/FDA the scan still runs but must list gaps in Limits. When the agent cannot prompt for sudo/FDA, default to the Step 3 user-run script handoff (`$OUT/elevated_collect.sh` + `README_ELEVATED.md`); agent imports `$OUT/elevated/` only after user runs it locally.
- **Time window**: parameterized (`WINDOW`); default `4d` for unified logs and `-14` days for recent secret-file mtime — widen for incident timeline.
- **Multi-agent split (optional)**: after pre-flight approval, run 3 read-only sub-agents in parallel:
  - **A** — system baseline (0) + credential triage/shell/SSH (1, 4) + extension audit (5) → `DOC1_credentials_triage.md`
  - **B** — persistence (3) + process/network + unified logs → `DOC2_persistence_network_logs.md`
  - **C** — timeline correlator (6) + executive report → `07_correlated_timeline.txt`, `00_EXECUTIVE_REPORT.md`
  Each sub-agent gets the Safety contract + a scope contract (read-only, write only under `$OUT`, no network/upload).
- **Sharing with team**: copy `~/.agents/skills/mac-compromise-scan/SKILL.md` into a shared skills repo or internal docs. Each member keeps their own `$OUT` outside shared folders; share only redacted reports. No secrets or user-specific paths belong in this file.

## Example Run (redacted)

Condensed record of a past run, for illustration only — do not treat as a checklist. Latest directive section above is the authoritative procedure.

- **Run ID**: `run-20261217-083733` · macOS 27.x · local user `<USER>` (WIB)
- **Reason**: suspected credential theft · **Window**: 4 days
- **Output**: `<OUT_DIR>/run-20261217-083733` (restricted path outside skill dir)
- **Model**: 3 read-only sub-agents (split A/B/C) after pre-flight approval
- **Notable findings**: plaintext AWS keys, SSH private keys, `.ovpn`, OAuth client_secret JSON and DB/token files in `~/Downloads`; a shell secrets file in `~/.zsh/` containing `AWS_SECRET_ACCESS_KEY`; gcloud ADC/credentials world-readable in `~/Downloads`; a LaunchAgent plist with embedded plaintext secret; two vendor-updater launch-item changes; unexplained high-volume `security` process log spike requiring parent-process attribution; Gatekeeper on, no system extensions, XProtect clean; no remote-access events or unexpected exfil tools.
- **Gaps**: sudo unavailable (`sfltool dumpbtm`, `profiles list -all`, root paths skipped); no FDA (TCC DB, QuarantineEventsV2 unreadable); `/private/var/folders` skipped; some logs truncated; Keychain contents not read by contract.
- **Outcome**: all remediation (credential rotation, origin verification, elevated rerun, spike attribution, MDM/EDR escalation) left `DEFERRED` pending user approval — see directive Steps 1–7.
