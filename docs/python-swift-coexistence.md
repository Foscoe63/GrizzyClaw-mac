# Python app and Swift UI data homes

The macOS app’s canonical data directory is **`~/Library/Application Support/GrizzyClaw`**. On first launch it copies an existing `~/.grizzyclaw` folder into Application Support and leaves a pointer file behind. Set `GRIZZYCLAW_HOME` to override.

The optional Python desktop app still defaults to `~/.grizzyclaw`. After migration, copy or symlink if you need both processes on one tree.

- **`config.yaml`** — merged on load; either app may save changes.
- **`workspaces.json`** — `active_workspace_id` and `baseline_workspace_id` are updated by the Swift UI when you select a workspace or set a baseline. Reload the Python app to pick up changes.
- **`sessions/`** — chat history JSON per workspace uses the same naming convention as the Python `AgentCore` session files (`{workspaceId}_gui_user.json`). The Swift Chat tab also writes **`{workspaceId}_gui_user_archived_<timestamp>.json`** when you use **New chat** (the active file is moved aside, then replaced with an empty session).
- **Import / export** — Swift can **Export…** / **Import…** transcripts (JSON array or Markdown with `## User` / `## Assistant` / `## System`). Imports overwrite the current workspace’s session file when persistence is on.
- **External edits** — If another process changes the session file on disk, the Swift app detects a newer modification time on sync and shows an informational line; use **Reload from disk** to re-read.

**Safe practice:** Avoid running heavy writes from both apps at the exact same moment. For backups, use **Create backup of ~/.grizzyclaw…** in the Swift app menu (or copy the folder in Finder) before risky edits.

Secrets (API keys) typically live in **`secrets.yaml`** (or provider env vars); including them in a zip backup can be convenient for restore but increases exposure—store archives accordingly.

## Scheduler ownership (Swift vs Python)

When the **GrizzyClaw macOS** app is running, the native scheduler writes **`~/.grizzyclaw/scheduler_owner.json`** (`owner: grizzyclaw-mac`, current PID). Cron and manual scheduled runs are skipped if another live process owns that file.

**Do not run the Python app’s `CronScheduler` at the same time** as the Swift app, or disable scheduling in one of them. On quit, the Swift app removes its owner file when the PID matches.

Disabled tasks are stored separately in **`scheduled_tasks_disabled.json`** (sidecar; does not mutate Python’s `scheduled_tasks.json` schema). Run history is append-only under **`scheduled_runs/`**.

## Scheduled tasks

Native cron runs inside the macOS app while it is open (no `launchd` / SMAppService yet). Configure tasks in the **Scheduler** sidebar tab or via `grizzyclaw.create_scheduled_task` / `list_scheduled_tasks` when enabled in workspace Tools.

- **`scheduled_tasks.json`** — task definitions (optional per-task `workspace_id`)
- **`scheduled_tasks_disabled.json`** — stopped task IDs
- **`scheduled_runs/`** — JSONL run log
- **`config.yaml`** — `scheduled_task_run_timeout_seconds`, `auto_start_native_daemon_at_launch`

## MCP (native vs Python fallback)

External MCP servers are invoked through the **native Swift MCP client** by default. Set **`GRIZZYCLAW_MCP_USE_PYTHON=1`** only to force the legacy `mcp_call_tool.py` helper. Headless paths (scheduled tasks, folder watchers, gateway sessions) use the same native path when it succeeds.
