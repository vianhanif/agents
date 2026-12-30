# Tool Recipes & Environment

Moved out of AGENTS.md — read the relevant section only when a task needs that tool.

> **Note — host-specific references.** Paths like `~/.codex/config.toml`, `~/.claude/mcp.json`, `~/.zshrc`, and tools like Warp or `uvx mcp-grafana` apply to macOS/other hosts only. On this host the canonical OpenCode config is `~/.config/opencode/opencode.json` (portable copy shipped as `opencode.json` in this repo). Keep the recipes below — just adapt these references to this host's config/env.

### MCP Protocols

**All MCP servers now run through the `9router-gateway` MCP server.** All MCP tools are accessed through this gateway.
- **Endpoint:** `${ROUTER9_GATEWAY_URL}`
- **Auth:** Pass your Gateway Key as a Bearer token (`Authorization: Bearer ${ROUTER9_GATEWAY_KEY}`), a header (`x-api-key: <key>`), or a query parameter (`?key=<key>`).
- **Namespacing:** Tools are prefixed with their instance slug: `<slug>__<toolName>` (e.g., `firecrawl__scrape`, `context7__query-docs`).

To add the gateway to your MCP configuration (e.g., `~/.claude/mcp.json` or `~/.config/opencode/opencode.json`):

```json
"9router-gateway": {
  "type": "remote",
  "url": "${ROUTER9_GATEWAY_URL}",
  "headers": {
    "Authorization": "Bearer ${ROUTER9_GATEWAY_KEY}"
  }
}
```

Remove standalone MCP server entries once configured.

**Exception — `grafana-prod` / `grafana-sandbox`:** these stay as local **stdio** servers (`uvx mcp-grafana`) in `~/.codex/config.toml` and are **not** gateway-registered. Sessions that only receive gateway-namespaced tools cannot call them — use the direct Grafana HTTP API instead (see the Grafana section below).

### Context7 — Library Documentation

Use `context7__resolve-library-id` and `context7__query-docs` (via the gateway) to fetch current documentation whenever the user asks about a library, framework, SDK, API, CLI tool, or cloud service — even well-known ones like React, Next.js, Prisma, Express, Tailwind, Django, or Spring Boot. This includes API syntax, configuration, version migration, library-specific debugging, setup instructions, and CLI tool usage. Use even when you think you know the answer — your training data may not reflect recent changes. Prefer this over web search for library docs.

**Do not use for:** refactoring, writing scripts from scratch, debugging business logic, code review, or general programming concepts.

### Steps

1. Call `context7__resolve-library-id` with `libraryName` and `query` — unless the user provides an exact library ID in `/org/project` format
2. Pick the best match (ID format: `/org/project`) by: exact name match, description relevance, code snippet count, source reputation (High/Medium preferred), and benchmark score (higher is better)
3. Call `context7__query-docs` with the selected library ID and the user's full question (not single words)
4. Answer using the fetched docs

---

### Firecrawl — Web Scraping & Research

Web scraping, search, and research — primary web tool via the gateway.

**Priority:** firecrawl (gateway) > Exa web search

**Search & discovery:**
- `firecrawl__firecrawl_search` — open-ended questions, multi-source research
- `firecrawl__firecrawl_developer_search` — developer/technical searches
- `firecrawl__firecrawl_map` — discover URLs on a site
- `firecrawl__firecrawl_feedback` / `firecrawl__firecrawl_search_feedback` — search feedback

**Extraction & scraping:**
- `firecrawl__firecrawl_scrape` — known URL, need page content (markdown or JSON)
- `firecrawl__firecrawl_extract` — structured data from specific pages
- `firecrawl__firecrawl_parse` — parse local files (PDF, DOCX, XLSX, etc.)
- `firecrawl__firecrawl_crawl` — bulk extraction across pages
- `firecrawl__firecrawl_check_crawl_status` — crawl progress

**Browsing & interaction:**
- `firecrawl__firecrawl_interact` — click, fill forms, navigate JS-rendered pages
- `firecrawl__firecrawl_interact_stop` — stop an active interaction session
- `firecrawl__firecrawl_agent` / `firecrawl__firecrawl_agent_status` — complex multi-step web research

**Monitoring:**
- `firecrawl__firecrawl_monitor_create` — track page changes over time
- `firecrawl__firecrawl_monitor_update` / `firecrawl__firecrawl_monitor_delete` / `firecrawl__firecrawl_monitor_get` / `firecrawl__firecrawl_monitor_list` — manage monitors
- `firecrawl__firecrawl_monitor_check` / `firecrawl__firecrawl_monitor_checks` / `firecrawl__firecrawl_monitor_run` — monitor runs & results

**Research (arXiv/GitHub):**
- `firecrawl__firecrawl_research_search_papers` — arXiv paper discovery
- `firecrawl__firecrawl_research_read_paper` / `firecrawl__firecrawl_research_inspect_paper` — read/inspect papers
- `firecrawl__firecrawl_research_related_papers` — related paper suggestions
- `firecrawl__firecrawl_research_search_github` — GitHub code/project search

**Format selection:** Use `json` + schema for specific data fields; use `markdown` for full page content.

---

### Metabase — Analytics Dashboards

Use `metabase-testing__*` tools via the gateway (registered instance slug: `metabase-testing`).

**Available environments:**
- Testing: `metabase-testing` — verification before production

**Workflow:**
1. `metabase-testing__list_databases` — find target DB
2. `metabase-testing__list_cards` / `metabase-testing__get_card` — inspect existing questions
3. `metabase-testing__execute_query` — ad-hoc SQL; `metabase-testing__create_card` — new saved questions
4. `metabase-testing__create_dashboard` / `metabase-testing__add_card_to_dashboard` — dashboard builds

**Permissions:** Use `metabase-testing__list_permission_groups` / `metabase-testing__get_collection_permissions` before modifying access.

---

### Grafana — Observability & Monitoring Dashboards

Grafana is **NOT gateway-registered** — use direct HTTP API via bash (`curl`) for all operations.

**Available environments:**
- Production: `grafana-prod` — `http://localhost:3001`
- Sandbox: `grafana-sandbox` — `http://localhost:3000`

**Start the tunnel (k8s port-forward, must be running first):**
```bash
# prod
kubectl --context arn:aws:eks:<AWS_REGION>:<PROD_ACCT>:cluster/<CLUSTER_NAME> \
  --namespace monitoring port-forward svc/grafana 3001:80

# sandbox
kubectl --context arn:aws:eks:<AWS_REGION>:<SANDBOX_ACCT>:cluster/<CLUSTER_NAME> \
  --namespace monitoring port-forward svc/grafana 3000:80
```

**Auth methods:**
1. **Service account token** (preferred for automation; from `~/.codex/config.toml`):
   ```bash
   TOK=$(grep -A5 'mcp_servers.grafana-prod.env' ~/.codex/config.toml | grep GRAFANA_SERVICE_ACCOUNT_TOKEN | cut -d'"' -f2)
   curl -H "Authorization: Bearer $TOK" http://localhost:3001/api/<endpoint>
   ```
2. **Basic auth** (interactive; uses shell env vars):
   ```bash
   # prod
   curl -u "$PROD_GRAFANA_USER:$PROD_GRAFANA_PASS" http://localhost:3001/api/<endpoint>
   # sandbox
   curl -u "$SANDBOX_GRAFANA_USER:$SANDBOX_GRAFANA_PASS" http://localhost:3000/api/<endpoint>
   ```

**Common endpoints:**
- `GET /api/search?type=dash-db` — list dashboards
- `GET /api/dashboards/uid/<uid>` — get dashboard by UID
- `GET /api/datasources` — list datasources (CloudWatch, Loki, Prometheus, Tempo) with numeric `id` + `uid`
- `GET /api/folders` — list folders
- `POST /api/datasources/proxy/<numeric-id>/loki/api/v1/query_range` — Loki range queries (uses datasource **numeric id**, not uid)
- `GET /api/health` — health check

**Loki query example (prod):**
```bash
TOK=$(grep -A5 'mcp_servers.grafana-prod.env' ~/.codex/config.toml | grep GRAFANA_SERVICE_ACCOUNT_TOKEN | cut -d'"' -f2)
LOKI_ID=$(curl -H "Authorization: Bearer $TOK" http://localhost:3001/api/datasources \
  | jq -r '.[] | select(.name=="Loki") | .id')  # numeric id (currently 2)

END_NS=$(( $(date +%s) * 1000000000 ))
START_NS=$(( END_NS - 3600000000000 ))   # 1h back

curl -H "Authorization: Bearer $TOK" \
  "http://localhost:3001/api/datasources/proxy/$LOKI_ID/loki/api/v1/query_range" \
  --data-urlencode 'query={app="core-api"}' \
  --data-urlencode "start=$START_NS" \
  --data-urlencode "end=$END_NS" \
  --data-urlencode 'limit=100' | jq -c '.data.result[] | {stream, n: (.values | length)}'
```

**Gotchas:**
- Grafana 12 proxy only accepts the datasource **numeric id**; uid-based proxy returns 400/404.
- `start` / `end` require Unix **nanoseconds** (RFC3339 also works). Loki rejects `now-1h` — compute the window in shell arithmetic.
- Port-forwards must be active. Verify first: `lsof -nP -iTCP:3001 -sTCP:LISTEN`.

---

### Jam — Bug Reports & Session Replays

Access Jam (jam.dev) bug reports and replays via the gateway (registered instance slug: `jam` — e.g., `jam__getDetails`, `jam__listJams`).

**Core flow (video/screenshot Jams):**
1. `jam__getDetails` — fetch Jam metadata (author, description, type, timestamps). Always call first to confirm type.
2. `jam__getVideoTranscript` / `jam__getVideoChapters` — speech transcript (WebVTT) and AI chapters for video Jams.
3. `jam__getConsoleLogs` / `jam__getNetworkRequests` / `jam__getUserEvents` — runtime errors, network activity, and interaction timeline.
4. `jam__getFrames` — extract visual still frames (overview grid, or `at`/window sampling) from video Jams.
5. `jam__getScreenshots` — image attachments from screenshot-type Jams only.
6. `jam__analyzeVideo` — extract user intents from a recording.
7. `jam__getMetadata` — custom metadata from the `jam.metadata()` SDK.

**Discovery & team:**
- `jam__search` — resolve a Jam from a UUID or jam.dev URL.
- `jam__listJams` / `jam__listMembers` / `jam__listFolders` — browse reports, find authors, organize.
- `jam__createFolder` / `jam__updateFolder` / `jam__deleteFolder` — manage folders (delete is destructive & irreversible; confirm first).

**Comments & reactions:**
- `jam__createComment` / `jam__editComment` / `jam__deleteComment` — notes on a Jam (Markdown; delete is destructive).
- `jam__addReaction` / `jam__removeReaction` — emoji reactions (🐛 💜 ✅ 👀 ❓ 👏 🔥 👍).

**Recording links:**
- `jam__listRecordingUrls` — connected domains (needed for logs).
- `jam__createRecordingLink` / `jam__updateRecordingLink` / `jam__getRecordingLink` / `jam__listRecordingLinks` / `jam__listRecordingLinkJams` / `jam__deleteRecordingLink` — manage reusable recording links.
- `jam__getRecordingUrlVerifyLink` — returns a verify URL a human must open to verify a connected domain.

**Updates & deletion:**
- `jam__updateJam` — rename, rewrite description, or move between folders.
- `jam__deleteJam` — destructive & not recoverable; confirm with the user first via the `question` tool.

---

### Sequential Thinking — Structured Reasoning

Use `sequential-thinking__sequentialthinking` via the gateway for high-ambiguity tasks.

This tool is **NOT** for default reasoning. Modern models already reason internally.

**When to use (conditional — only for high-ambiguity tasks):**
- **Planner**: Large refactors, migrations, architectural changes
- **Reviewer**: Complex diff analysis with cross-cutting concerns
- **Analyzer**: Root cause investigation with branching hypotheses

**When NOT to use:**
- **Coder**: Never during implementation — execute, don't philosophize
- **Tester**: Never during normal test execution
- Any execution-heavy task (shell, filesystem, edit loops)

**Rules:**
- Max **5 thoughts** per invocation — no infinite chains
- **No revisions** — commit and move forward
- **No branching** — linear chain only
- If unsure after 5 thoughts, ask the user clarifying questions to proceed
- Prefer fast execution over thorough decomposition for simple tasks

---

### Lean-ctx — Code Intelligence

Provides fast, context-aware code exploration and understanding. Available as a bundled Warp skill (`lean-ctx`).

**MANDATORY TOOL SELECTION:**
- Understand code / find answers / before editing → `ctx_compose` (call FIRST)
- Read a file → `ctx_read` (use mode=signatures for overview, mode=full for details)
- Find a symbol by name (exact) → `ctx_symbol`
- Search code by pattern (fuzzy) → `ctx_search`
- Search by meaning (concepts) → `ctx_semantic_search`
- Find files by pattern (glob) → `ctx_glob`
- Project structure → `ctx_tree`
- Who calls this / call graph → `ctx_callgraph`
- Session state / memory → `ctx_session` / `ctx_knowledge`

**Anti-patterns — do NOT:**
- Chain ctx_search → ctx_read → ctx_symbol — one ctx_compose replaces all three
- Use ctx_read(mode=full) for orientation — use mode=signatures
- Use ctx_callgraph for const/static/variable references — use grep or ctx_compose instead

**PARALLEL tool calls:** fire independent calls in the SAME turn — don't sequence them.
ctx_compose bundles multiple lookups into one call; for anything it doesn't cover, batch independent reads/searches together.

**Output style:** concise — bullet points over paragraphs, skip filler words and hedging, 1-sentence explanations max, then code/action.

---

### Serena — LSP Code Intelligence

Provides LSP-level code analysis alongside lean-ctx.

| Scenario | Tool |
|----------|------|
| Understand code structure | lean-ctx ctx_compose FIRST |
| Find symbol declaration | serena find_declaration |
| Find symbol references | serena find_referencing_symbols |
| Find implementations | serena find_implementations |
| Rename symbol across files | serena rename_symbol |
| Insert/replace/delete code | serena insert_after_symbol / replace_content / safe_delete_symbol |
| Get file diagnostics | serena get_diagnostics_for_file |

**Precedence:** lean-ctx for understanding/discovery, serena for precise LSP operations.
Prefer serena for rename/refactor that needs cross-file correctness.

---

### MCP Tool Coordination

When multiple MCPs overlap capabilities:
- **Code understanding** → lean-ctx ctx_compose first
- **Code editing** → serena symbol operations
- **Web research** → firecrawl__* via the gateway
- **Library docs** → context7__* via the gateway
- **Bug reports / session replays** → jam__* via the gateway
- **Analytics/SQL** → metabase-testing__* via the gateway
- **Observability / logs / metrics / dashboards** → grafana direct HTTP API (curl)
- **Structured reasoning (high-ambiguity only)** → sequential-thinking__sequentialthinking via the gateway

---

## Local Tools

The following tools are available for development workflows:

### glab — GitLab CLI
Primary interface for GitLab merge requests and project management.

```bash
glab mr view <id>              # View MR details
glab mr diff <id>              # View MR diff
glab mr note <id> -m "review"  # Post a comment on MR
glab api <endpoint>            # Direct API access
```

### git-review-cli — MR Review Tool
Automates MR diff fetching, local checkout, and review posting.

```bash
git-review-cli https://gitlab.com/org/project/-/merge_requests/123
git-review-cli https://gitlab.com/org/project/-/merge_requests/123 --caveman   # Quick review
git-review-cli https://gitlab.com/org/project/-/merge_requests/123 --deep      # Deep review
git-review-cli <MR_ID>                    # Shorthand (current repo)
git-review-cli <ID> --post /tmp/review.md # Post a review file
```

**Prerequisite:** Authenticate glab first (`glab auth login` or set `GITLAB_TOKEN`).

### multilogs — Kubernetes Log Aggregation
Aggregate logs from multiple Kubernetes pods across services.

```bash
multilogs -s 10m -o <app1> <app2>     # Fetch last 10 min to file
multilogs <app-name>                   # Stream logs from all pods
multilogs -h                          # Show help
```

**Gotcha:** When called from a non-interactive shell (e.g., via bash tool), prepend `source ~/.zshrc`:
```bash
source ~/.zshrc && multilogs -s 10m -o core-api core-worker
```

### pod-app-list — List Kubernetes Apps
Lists all unique `app` labels from running pods.

```bash
pod-app-list   # Returns sorted, deduplicated app names
```

---

## Tool Gotchas

- **Metabase MCP**: slow queries time out; `opencode.json` sets `execution: 120000`. On timeout, retry once before falling back.
- **Unknown MCP tools**: never call tools not in the loaded tool list (`list_tools`, `swap__run_command`, `glr_glab.*` do not exist). Use the documented names only.
- **Bash `status` is readonly** — never assign `status=...`; use another variable name.
- **Shell scanner parse failures**: long compound commands (`&&` chains, heredoc + `node -e`, `glab mr create` inline) can fail with `Portable shell scanner cannot analyze command`. Write a small script file and run it, or split into simpler commands.
- **`git push --force-with-lease`** is allowed by policy (only plain `--force` asks).
