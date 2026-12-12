# GrizzyClaw (macOS, Swift)

Native macOS rebuild of GrizzyClaw in Swift. This repo contains the SwiftUI desktop app, shared runtime and agent modules, a headless CLI control plane, and optional Apple silicon MLX-backed local inference support.

The Swift app is a sibling to the legacy Python/PyInstaller build. They share the same user-data layout under `~/.grizzyclaw/`, but this repository ships the native macOS implementation.

## Features

### Main app

- Chat-first main window with sidebar navigation (Chat + **Multi-Agent** sub-tabs)
- **Command palette** (⌘K) for navigation, slash commands, and workspace switching
- **Global hotkey** Ctrl+Shift+Space toggles the quick prompt panel from any app (Carbon hot key; no Accessibility permission needed)
- **Quick Prompt** floating panel (⌃⇧Space from any app, or the menu bar) with send-and-stay / send-and-dismiss
- Menu bar extra showing streaming status, active workspace, and quick actions
- **App Intents / Shortcuts**: send a prompt, switch workspace, run a scheduled task, query memory
- Workspace-aware chat sessions
- Prompt caching via **Summary Mode** (summarize long chats and continue with a compact summary + recent turns)
- Dedicated Workspaces window
- Theme-aware SwiftUI shell and status bar (includes **Neon**, a colorful cyberpunk palette inspired by [Osaurus](https://github.com/jjang-ai/osaurus) Neon)
- Finder shortcuts for the shared `~/.grizzyclaw` data directory

### Prompt caching (Summary Mode)

The chat composer includes controls to reduce context size for long-running sessions:

- **Summarize chat**: generates a compact summary of the current chat transcript (no tool calls).
- **Use summary**: when enabled, subsequent sends include the summary as a `.system` message plus a small tail window of recent messages (instead of sending the entire chat history).
- **Clear summary**: clears the cached summary and turns off Summary Mode so you can go back to normal chat behavior.

### Dedicated windows and tools

- Workspaces
- Memory
- Scheduled Tasks
- Browser Automation
- Sessions
- Conversation History
- Usage & Performance
- Swarm Activity
- Sub-agents
- Watchers
- Automation Triggers
- **Agent Flows** — node canvas of workspaces wired together and run in sequence
- **Local Models** — download, inspect, and serve bundled MLX models
- **Document Index** — index folders into memory for retrieval-augmented answers
- Preferences (including **Orchestrator** and **Allowed Directories**)
- Visual Canvas (native SwiftUI A2UI cards/tables/charts plus HTML preview)
- Control REST API (`docs/rest-api.md`) and gateway WebSocket (ping/pong, continuation, binary)
- Gemini, Azure OpenAI, Bedrock (compat URL), xAI/Grok, and DeepSeek providers

### Workspace and agent features

- Persistent workspace selection and active workspace tracking
- Workspace templates and built-in template catalog
- Workspace memory stored in SQLite
- **Swarm** leader + specialist workspaces, inter-agent channels, and optional shared memory (see [Swarm and multi-agent](#swarm-and-multi-agent))
- **Sub-agents** — background `SPAWN_SUBAGENT` runs with depth/timeout limits per workspace
- Workspace-specific provider, model, and autonomy settings
- Global ClawHub skill defaults in `config.yaml` with per-workspace/per-agent `enabled_skills` overrides
- Specialist templates can ship their own skill sets (for example research or personal agents)
- **Allowed Directories** policy: agent file tools (read/write/edit/list/delete) only operate inside the folders you approve
- Chat import and export helpers
- Visual canvas extraction and dedicated canvas window

### Provider and inference support

- OpenAI-compatible providers
- Anthropic support
- Ollama support
- LM Studio support (OpenAI-compat and native v1)
- **[oMLX](https://github.com/jundot/omlx)** — OpenAI-compatible MLX server (`omlx_url`, default `http://localhost:8000/v1`)
- **[vMLX](https://github.com/jjang-ai/vmlx)** — OpenAI-compatible MLX server (`vmlx_url`, default `http://localhost:8000/v1`; model id often `local`)
- OpenRouter, Cursor, and OpenCode Zen provider support in preferences
- Apple silicon **bundled MLX** inference (`llm_provider: mlx`) with Hugging Face model download/cache under `~/.grizzyclaw/mlx_models/`
- Built-in **local model server** exposing OpenAI `/v1` and Ollama `/api` endpoints (loopback only) backed by bundled MLX
- Workspace **Refresh model list** probes the configured provider (including oMLX/vMLX on the LAN)

### Automation and orchestration

- Scheduled task persistence and **native in-app cron** (sleep-until-next-due poll loop)
- Folder watchers stored under `~/.grizzyclaw/watchers/`
- Automation trigger persistence
- **Orchestrator** identity and delegation settings (`~/.grizzyclaw/orchestrator.json`): spawn permissions, tool access, RAM safety, and an agent-facing `config`/`spawn_subagent` tool pair
- Swarm setup wizard, readiness checks, **Swarm activity** log, and **Sub-agents** monitor (daemon gateway; see [Swarm and multi-agent](#swarm-and-multi-agent))

### MCP and integration surfaces

- MCP server configuration and discovery (including Bonjour browse in Preferences)
- Local MCP process control and autostart
- MCP marketplace catalog support
- Native MCP tool calling and identity resolution (Python `mcp_call_tool.py` optional via `GRIZZYCLAW_MCP_USE_PYTHON=1`)
- GUI MCP transcript filtering/preferences
- Bundled **Osaurus** plugin manifests and built-in skills (registry parity; native time/reminders tools where supported)
- **Agent self-management tools**: agents can list/create/update/delete watchers, add/update/remove/enable MCP servers, and list/create/update workspaces (mutations require approval)
- **Google tools** (Preferences → Google): `gmail_search/read/send` and `calendar_list/create/delete` via OAuth loopback (`http://127.0.0.1:8765`); credentials live in the Keychain, and sending mail or changing events needs approval
- **Built-in system tools** per agent: `read_file`/`write_file`/`search_files`/`move_file`/`file_info` (on by default) and `shell_exec` (off by default), toggled in the workspace editor and enforced at execution time
- Tools that are not implemented (graph memory search) are hidden from the model rather than returning stub results; Apple Music, Office and Maps write actions return an explicit "not available" error
- In-process **`grizzyclaw_air`** tool catalog in the workspace **Tools** tab (Air parity for workspace chat)

### Privacy and memory

- On-device **Privacy Filter** with PII detection for emails, phones, SSNs, credit cards, API keys, and more
- Configurable fail-closed security model with redaction before cloud sends
- **Hybrid Memory System** with 3-layer architecture: identity, pinned, and episode memories
- Salience scoring and background compaction for stale low-value memories
- Semantic memory search across layers with match reasoning
- Cross-workspace memory browser with layer filtering
- **Document Index** folders indexed as RAG chunks and injected into prompts when relevant
- `/remember`, `/showmemories`, and `/forget` slash commands for explicit memory capture

### Diagnostics and control plane

- `doctor` runtime report
- Loopback HTTP control plane
- `GET /health`
- `GET /doctor`
- Launch diagnostics logging

## Project Structure

| Path | Role |
|---|---|
| `Package.swift` | SwiftPM manifest for the GUI app, CLI, shared libraries, and tests |
| `Sources/GrizzyClawCore/` | Paths, config loading, workspace persistence, MCP runtime, local HTTP control plane, memory DB access, watcher/task/trigger persistence |
| `Sources/GrizzyClawAgent/` | Chat pipeline, prompt augmentation, transcript filtering, tool-call parsing/validation, provider stream clients |
| `Sources/GrizzyClawMLX/` | MLX stream client, MLX model cache, Hugging Face model integration |
| `Sources/GrizzyClawUI/` | SwiftUI app shell, chat UI, workspaces UI, browser/memory/scheduler windows, preferences, watchers, usage dashboard, visual canvas |
| `Sources/RunGrizzy/` | SwiftPM GUI entrypoint for `swift run GrizzyClaw` |
| `Sources/GrizzyClawCLI/` | Headless CLI for diagnostics and the localhost control plane |
| `App/MacHost/` | Thin Xcode app host entrypoint |
| `Tests/GrizzyClawCoreTests/` | Core/runtime test target |
| `Tests/GrizzyClawAgentTests/` | Agent and prompt/tooling test target |
| `docs/` | Xcode/SPM notes, migration roadmap, parity checklist, coexistence notes, next tasks |

## Requirements

- macOS 14+
- Xcode 15+ recommended
- Swift toolchain compatible with `swift-tools-version: 6.1`

## Build and Run

### SwiftPM GUI app

```bash
cd GrizzyClaw-mac
swift build
swift run GrizzyClaw
```

`swift run GrizzyClaw` launches the SwiftUI app using `Sources/RunGrizzy/RunGrizzyEntry.swift`.

### Tests

Use the helper script so tests do not share SwiftPM output with Xcode (parallel builds can leave invalid `.cstemp` signatures and break `swift test` codesign):

```bash
./Scripts/test.sh
```

Equivalent manual command:

```bash
swift test --build-path .build/swift-test
```

If you still see `invalid or unsupported format for signature` on an `.xctest`, remove stale artifacts and retry:

```bash
find .build -name '*.cstemp' -delete
rm -rf .build/swift-test
./Scripts/test.sh
```

Current test targets include:

- `GrizzyClawCoreTests`
- `GrizzyClawAgentTests`

## CLI Diagnostics and Control Plane

GrizzyClaw includes a small loopback HTTP control plane and a `doctor` report for runtime inspection.

### Print health JSON

```bash
swift run GrizzyClawCLI doctor
swift run GrizzyClawCLI doctor --pretty
```

### Serve localhost control endpoints

```bash
swift run GrizzyClawCLI serve
swift run GrizzyClawCLI serve --port 18765 --bind 127.0.0.1
```

Endpoints:

- `GET /health`
- `GET /doctor`

Press `Enter` to stop the server.

## Swarm and multi-agent

GrizzyClaw supports coordinating multiple agents: a **Leader** that delegates work to **specialists**, optional **consensus** synthesis, **shared memory** on a channel, and **sub-agents** for parallel background runs. Configuration lives in `workspaces.json` per workspace; the macOS app provides setup, editing, and monitoring UIs aligned with the Python desktop app.

### Concepts

| Piece | What it does |
|-------|----------------|
| **Leader** | Primary workspace on a swarm channel. Can `@mention` specialists (e.g. `@code_assistant`, `@research_assistant`) to hand off subtasks. |
| **Specialists** | Focused workspaces (planning, coding, lint, test, research, personal, etc.) on the same **inter-agent channel**. |
| **Inter-agent channel** | Named lane (default `default`). Only workspaces with inter-agent enabled and the same channel can message each other. |
| **Shared memory** | When enabled, workspaces on the same channel share a memory database for swarm context. |
| **Auto-delegate** | Leader policy: `@slug` lines in the leader’s reply are executed automatically. |
| **Consensus** | After specialists respond, the leader is called again to merge replies into one answer. |
| **Sub-agents** | Tool-driven background runs (`SPAWN_SUBAGENT`) for parallel or nested work—not the same as @mention swarm delegation, but configurable on the same **Swarm** workspace tab. |

Delegation uses workspace slugs derived from display names (e.g. **Planning Assistant** → `@planning_assistant`). Specialist system prompts come from bundled `swarm_workspace_templates.json` (parity with Python `WORKSPACE_TEMPLATES`).

### Swarm setup (Preferences → Swarm Setup)

One-shot wizard to create or update Leader + specialist workspaces:

- **Presets:** Software factory, Personal assistant, Hybrid (each with its own specialist checklist; Leader is always included).
- **Specialists (examples):** Planning, Code, Linting Pro, Testing Pro, Research, Personal — toggled per preset.
- **Inter-agent channel** — shared channel name for the whole swarm.
- **Apply / update system prompts** — optional refresh of `system_prompt` from templates when applying.
- **Leader policy:** auto-delegate on `@mentions`, consensus synthesis.
- **Readiness** — whether a Leader exists on the channel and how many specialists are configured.
- **Copy test prompt** — sample delegation lines for smoke-testing the roster.

Use **Apply setup** to write workspaces into `~/.grizzyclaw/workspaces.json`.

### Per-workspace swarm settings (Workspaces → Edit → Swarm)

Fine-grained control for any agent:

- **Inter-agent messaging** — allow `@workspace` / `@slug` delegation to and from other agents.
- **Inter-agent channel** — must match peers (empty = `default`).
- **Shared memory** — share memory DB with other agents on the same channel.
- **Leader: auto-delegate** — run `@mentions` from leader replies automatically.
- **Leader: consensus** — wait for specialist runs and synthesize one leader answer.
- **Sub-agents** — enable `SPAWN_SUBAGENT`, max spawn depth (1–5), max children per parent (1–20), default run timeout (seconds or no timeout).

New workspaces from the default template can start with inter-agent and leader-oriented prompts enabled; specialists are assigned roles such as `leader`, `specialist_planning`, `specialist_coding`, etc.

### Monitoring and control

| Window | Menu / sidebar | Purpose |
|--------|----------------|---------|
| **Swarm activity** | View → Swarm activity… / sidebar | Recent swarm events (delegations, claims, consensus). Refreshes from the **daemon gateway**. |
| **Sub-agents** | View → Sub-agents… / sidebar | Active and completed `SPAWN_SUBAGENT` runs across workspaces; **Kill selected**; auto-refresh every 2s while open. |

Both windows need the GrizzyClaw **daemon** reachable (Unix socket `~/.grizzyclaw/daemon.sock`). If the gateway requires auth, set **Gateway Auth Token** under **Preferences → Integrations** (`gateway_auth_token` in `config.yaml`).

Manage the daemon from **Preferences → Daemon** (status, start/stop).

### Main window chat vs orchestration

The main chat pane has two sub-tabs:

- **Chat** — streaming conversation with the active workspace’s LLM (tools, MCP, Summary Mode, etc.).
- **Multi-Agent** — native channel specialists, `@mention` auto-delegate, `spawn_subagent`, and leader consensus synthesis (no Python daemon required).
- **Memory** — pin, recategorize, cross-workspace browser, dedupe/merge, optional embedding search.
- **Usage** — provider/model token breakdown from `usage.jsonl` plus log export.

Use **Swarm Setup** plus a Leader workspace on your channel for real multi-agent workflows; use **Swarm activity** and **Sub-agents** to observe runs.

## Build the Xcode App

The GrizzyClaw Mac app icon lives in `App/MacHost/Assets.xcassets` (`AppIcon` set, sourced from the bundled claw artwork).

1. Open `GrizzyClawMac.xcodeproj`
2. Select the `GrizzyClawMac` scheme
3. Run with `Cmd+R`

For detailed Xcode troubleshooting, see [docs/xcode-app-target.md](docs/xcode-app-target.md).

Command-line build:

```bash
cd GrizzyClaw-mac
xcodebuild -project GrizzyClawMac.xcodeproj -scheme GrizzyClawMac -configuration Debug build
```

For more Xcode-specific details, see `docs/xcode-app-target.md`.

## Runtime Data Layout

The app uses the shared GrizzyClaw data root:

- `~/.grizzyclaw/config.yaml`
- `~/.grizzyclaw/workspaces.json`
- `~/.grizzyclaw/sessions/`
- `~/.grizzyclaw/workspace_templates.json`
- `~/.grizzyclaw/skill_marketplace.json`
- `~/.grizzyclaw/skills.json`
- `~/.grizzyclaw/watchers/`
- `~/.grizzyclaw/scheduled_tasks.json`
- `~/.grizzyclaw/scheduled_tasks_disabled.json`
- `~/.grizzyclaw/scheduled_runs/` (append-only run log)
- `~/.grizzyclaw/scheduler_owner.json` (Swift mac app cron ownership)
- `~/.grizzyclaw/triggers.json`
- `~/.grizzyclaw/daemon.sock`
- `~/.grizzyclaw/daemon_stderr.log`
- `~/.grizzyclaw/mlx_models/`
- Per-workspace `swarm_role`, `inter_agent_channel`, `use_shared_memory`, and sub-agent limits in `workspaces.json` (see [Swarm and multi-agent](#swarm-and-multi-agent))

`config.yaml` now acts as the source of truth for global/default ClawHub skills. A workspace only writes `enabled_skills` in `workspaces.json` when that agent should override the global defaults.

### Scheduled tasks

Cron runs **inside the GrizzyClaw macOS app** while it is open. There is no background `launchd` job or SMAppService yet—quit the app and scheduled fires stop.

- Edit tasks in the **Scheduler** sidebar tab or via MCP tools (`create_scheduled_task`, `update_scheduled_task`, `delete_scheduled_task`, `list_scheduled_tasks`; `run_scheduled_task` waits for completion by default — pass `wait: false` to fire-and-forget).
- All task writes go through **`ScheduledTasksRepository`** (single disk + notification path for UI and MCP).
- After scheduler changes, run the smoke checklist in [docs/scheduler-checklist.md](docs/scheduler-checklist.md).
- Optional per-task **`workspace_id`** overrides the active workspace for that run.
- **`scheduled_task_run_timeout_seconds`** in `config.yaml` caps each run (default from Preferences → Scheduler).
- **`auto_start_native_daemon_at_launch`** starts the built-in gateway daemon at app launch (Preferences → Daemon).
- See also [python-swift-coexistence.md](docs/python-swift-coexistence.md) for scheduler ownership when both Swift and Python apps are installed.

External MCP tools use the **native Swift MCP client** by default; set `GRIZZYCLAW_MCP_USE_PYTHON=1` only to force the legacy Python helper.

## Preferences Surface

The Preferences window currently includes these sections:

- General
- LLM Providers
- Telegram
- WhatsApp
- Appearance
- Daemon
- Prompts_Rules
- ClawHub
- MCP Servers
- Swarm Setup
- Security
- Integrations

The ClawHub preferences pane manages global/default `enabled_skills`. The workspace editor Skills tab can inherit those defaults or save an explicit override for a specific workspace/agent.

**Swarm Setup** configures Leader + specialist rosters and channels. **Integrations** includes an optional **Gateway Auth Token** for swarm/sub-agent gateway APIs when the daemon requires it.

## MLX Notes

On Apple silicon, you can use MLX-backed local inference with `llm_provider: mlx`. MLX models are cached under Application Support/`GrizzyClaw/mlx_models/` by default, or you can override the model download root with `mlx_models_directory` in Settings or workspace config.

### Xcode: `constexpr if is a C++17 extension` (mlx-swift)

A clean Xcode build of `Cmlx` often reports Metal diagnostics in `steel_attention.h` / `integral_constant.h`:

`Constexpr if is a C++17 extension`

The Xcode project forces C++17 (`CLANG_CXX_LANGUAGE_STANDARD`, `MTL_COMPILER_FLAGS`, Package.swift `cxxLanguageStandard`) for app and package C++. That does **not** reach SwiftPM’s synthetic `PACKAGE-RESOURCE:Cmlx` Metal target ([mlx-swift#342](https://github.com/ml-explore/mlx-swift/issues/342)). The `GrizzyClawMac` scheme runs `Scripts/patch-mlx-swift-metal-warnings.sh` before building; it wraps the generated `steel_attention.metal` translation unit in a clang diagnostic guard. Do not edit those files by hand under DerivedData — package updates restore them, and the script re-applies the guard.

### oMLX and vMLX (OpenAI-compatible HTTP)

Both providers speak the OpenAI `/v1` API. Configure them under **Preferences → LLM Providers** or per-workspace in the editor (**LLM** and **Custom provider URLs**).

| Key | Purpose |
|-----|---------|
| `omlx_url` / `vmlx_url` | Base URL including `/v1` (default `http://localhost:8000/v1`) |
| `omlx_model` / `vmlx_model` | Model id returned by the server’s `GET /v1/models` |
| `omlx_api_key` / `vmlx_api_key` | Optional Bearer token when the server requires auth |

**This Mac:** use `http://localhost:8000/v1` (or another port if you changed it).

**Another Mac on your network:** set the URL to `http://<lan-ip>:<port>/v1`. The remote server must listen on all interfaces, not only localhost — for example:

```bash
# vMLX on the machine that runs inference
vmlx serve --host 0.0.0.0 --port 8000
```

Use a different port for vMLX if oMLX already uses 8000 (e.g. `vmlx serve --port 8001`). GrizzyClaw normalizes schemeless hosts as `http://` and uses the local-network session for model discovery and chat.

macOS may prompt for **Local Network** access the first time you reach a LAN server; the app’s Info.plist includes `NSLocalNetworkUsageDescription` for LLM and MCP traffic.

## Shipping notes

- **Data home:** `~/Library/Application Support/GrizzyClaw`. Existing `~/.grizzyclaw` is copied once on first launch. Override with `GRIZZYCLAW_HOME`. See `docs/python-swift-coexistence.md`.
- **First run:** setup wizard ends on a Ready step. Chat stays the main surface; tools open an inspector. Settings is Cmd+,.
- **Menu bar / Dock:** pawprint extra can show the window or quit. Closing the last window hides the Dock icon (toggle in Settings → General).
- **Telegram:** Preferences token + long polling; tools cover send, list chats, history, reactions, and file send.
- **Bedrock:** ConverseStream in `bedrock_region` with a Bedrock API key or IAM SigV4. `bedrock_protocol: openai` or `bedrock_url` still uses OpenAI-compat.
- **Plugins:** `.dylib` plugins run in embedded `Contents/Helpers/GrizzyClawCLI` (`scripts/embed-plugin-host.sh`). Override with `GRIZZY_PLUGIN_HOST`.
- **App Store:** sandbox entitlements, hardened runtime, thinning (`scripts/appstore-thin.sh`), signing/notarize (`scripts/sign-notarize.sh`), and review notes (`docs/app-store-review.md`).
- **Marketplace:** remote catalog + optional token for ratings/installs; `download_url` installs `SKILL.md` into the skills folder.
- **Memory:** FTS5 + NSW vector index (local vec DB) + RRF.
- **A2UI:** surface / row / column / tabs / checkbox / slider / choice / image / canvas actions.

## Documentation

- `docs/parity-checklist.md`
- `docs/xcode-app-target.md`
- `docs/swift-migration-roadmap.md`
- `docs/python-swift-coexistence.md`
- `docs/next-tasks.md`

## Privacy, Memory, and Visual Canvas

### Privacy Filter

The native macOS app includes an on-device privacy filter:

- Detects PII types: email, phone, SSN, credit cards, IP addresses, API keys, bearer tokens, passwords, and dates of birth
- Redacts matched content with `[REDACTED <TYPE>]` placeholders before cloud sends
- Configurable via **Preferences → Security**: enable/disable, fail-closed behavior, minimum confidence threshold
- Logs detections to `~/.grizzyclaw/privacy_filter_log.jsonl` for audit

### Hybrid Memory System

The memory system now supports three layers:

- **Identity**: persistent facts about the user/agent
- **Pinned**: explicitly pinned facts
- **Episode**: session-specific memories with salience scoring

Features include:

- Hybrid search: FTS5 + optional embeddings with reciprocal-rank fusion
- Background compaction of stale low-value episodes
- Cross-workspace memory browser in the Memory window
- Layer filtering with salience-based ranking

### Visual Canvas

GrizzyClaw supports rendering interactive A2UI cards, tables, charts, forms, buttons, and canvas stacks:

- In-chat prompts can emit ` ```a2ui ` code blocks containing JSON payloads
- The Visual Canvas window renders interactive cards with title/body extraction
- WebSocket protocol supports remote canvas updates from the gateway daemon
- WebKit-backed renderer with fallback JSON preview

## Relationship to the Python App

- This repo is the native Swift/macOS implementation.
- The Python app remains separate.
- Both use the same `~/.grizzyclaw/` data layout for compatibility.
- Bundle ID for the Xcode target is currently `com.grizzyclaw.macos`; change it before store distribution or notarization.
