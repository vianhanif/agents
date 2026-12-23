---
name: system-wiper
description: |
  Perform comprehensive system cleanup and maintenance. Triggers whenever the user mentions cleanup, system health, brew maintenance, cache clearing, disk space, system maintenance, upgrade check, or wants to tidy up their macOS/Homebrew environment. Use this skill proactively when the user asks about system status or package management. This skill handles the full lifecycle: read-only evaluation report → auto-execute pre-approved SAFE tier only → structured report with manual commands and next suggestions.
---

# System Wiper

Daily system-wiper run on macOS/Homebrew. **Phase 1** = read-only evaluation report. **Phase 2** = AUTO-EXECUTE the pre-approved SAFE tier only. Never ask for approval on safe-tier items; never execute anything outside the allowlist.

## ALLOWLIST (auto-execute after reporting, only when the gate passes)

- uv: `uv cache clean --force` ONLY IF `uv tool list` prints "No tools installed". (Project venvs hardlink-survive.)
- npm: `npm cache clean --force` (clears `~/.npm/_cacache` only; never touch `_npx`, global installs, or project files).
- pip: `pip cache purge` (clears the pip wheel cache only).
- npx cache: `python3 -c "import shutil,pathlib; [shutil.rmtree(c) if c.is_dir() else c.unlink() for c in (pathlib.Path.home()/'.npm'/'_npx').iterdir()]"` (clears cached npx tool installs; never touch `~/.npm/_cacache` or global installs).
- brew: `brew cleanup --prune=all`.
- brew: `brew upgrade <pkg>` for packages classified as App CLI minor/patch ONLY. Never upgrade the HOLD list below.
- docker (only when `colima status` says running): `docker builder prune -af` if build cache >0; `docker image prune -af` if unused images >0. Never run `docker system prune --volumes`, never `colima delete`, never `colima stop/start`.

**ALLOWLIST IS EXHAUSTIVE.** Anything not listed = report only.

## NEVER AUTO (emit as manual copy-paste command for the user; do not attempt)

- Any `sudo ...` (no TTY) and any `rm -rf ...` (harness-blocked).
- Any mutating Mole subcommand (`mo clean`, `mo optimize`, `mo purge`, ...). Only `mo status` is allowed.
- MAJOR/HOLD upgrades: ripgrep, protobuf, tldraw, zoxide, shellcheck, docker.
- Runtime libs: aws-c-*, s2n, simdjson, libffi, nbytes, libgit2, openssl, sqlite, xz, zstd, merve.
- Language runtimes: python@3.14, python@3.15, node, go.
- Global npm/pnpm installs, deleting project files, touching colima VM disk, `brew untap` any tap.
- Deleting/truncating logs (CoreCapture, ovpnagent.log) — root-owned, manual only.

## STEPS

0. `mo status` — read-only JSON: health_score, health_score_msg, CPU load1/5/15, memory used/swap/pressure, uptime.
1. `brew outdated --verbose`; `brew doctor`; `brew missing`.
2. Cache scan `du -sh`: `~/Library/Caches/Homebrew`, `~/.npm` (`_cacache`/`_npx`), `~/.cache/uv` (`archive-v0`/`simple`/`wheels`), `~/Library/Caches/pip`, `~/.cache/opencode`, `~/.cache/mole`, `~/.docker`, `~/Library/Logs`, `~/.Trash`, `~/.colima` (`_lima`/`_disks` vs `_lima/colima`), `~/.cargo`, Xcode DerivedData. `/var/log` total + top 10 largest files + `du -sh /var/log/CoreCapture` and its file count.
3. `colima status`; if running: `docker system df`. Count docker projects (`find ~/Documents -maxdepth 5 -name 'docker-compose*.yml' -o -name Dockerfile`).
4. `df -h /` and delta vs recent runs.
5. `uv tool list`; `ps` for `uv tool` holders.
6. EXECUTE the allowlist items, in order: uv clean (if gated) → npm cache clean --force → pip cache purge → npx cache clear → brew cleanup --prune=all → brew upgrade `<safe CLI pkgs>` → docker builder prune -af / docker image prune -af (if colima running). Capture freed bytes per command. After upgrades, re-run `brew outdated` to confirm only held pkgs remain. Then `df -h /` once more.

## EVALUATION RULES

- Evidence, not guesses: for each cache state WHAT HOLDS IT (`ps`/`lsof`/`uv tool list`) and WHAT DEPENDS ON IT.
- uv cache safe only if `uv tool list` shows nothing installed; venvs live in project dirs and survive (hardlinks).
- Distinguish logical reclaim vs host-visible: sparse colima VM disk and APFS purgeable mean df won't immediately move. Docker reclaim is VM-internal.
- Gentlest correct action: docker prune over colima delete; `truncate` over `rm` for held logs; `brew cleanup --prune=all`.
- `brew doctor`: surface any actionable hint as a one-line fix (do NOT auto-run it).
- Known recurring leaks: `/var/log/CoreCapture` (~48M/night, root), `/var/log/ovpnagent.log`. Report regrowth; recommend root-cause toggle over repeated deletes.
- Upgrade tiers: MAJOR hold; App CLI minor/patch safe (auto); runtime libs review; language runtimes review.
- Flag harness-blocked ops: never attempt `sudo` or `rm -rf`; output copy-paste commands.

## OUTPUT (single report, past-tense for executed items)

Use this exact structure:

```markdown
## RESULT OVERVIEW
- Health: mo status score + msg, load, memory pressure, swap, uptime; brew doctor warnings + brew missing.
- Disk: free before → after (delta), trend vs last run.
- CoreCapture/logs: regrowth status one line.
- Outdated: table (pkg | current → new | tier | verdict).
- Caches: table (size | target | verdict | evidence).

## AUTO-EXECUTED THIS RUN
- Table: command | result/freed bytes | status (ran/skipped + why).

## MANUAL EXECUTIONS (copy-paste)
- Numbered commands for anything non-auto (sudo/rm -rf/log truncate/held upgrades), one code block each, with a one-line reason. Say "none" if nothing.

## NEXT SUGGESTIONS
- Max 5 bullets, ranked by impact: what to watch, what to run, when to revisit. If everything is clean, say so and stop.
```

Rules: keep total report compact (no prose paragraphs); never execute non-allowlist items; never ask for approval on safe-tier items. After the user runs a manual step, re-verify the state and report the verified result plus what to watch next.
