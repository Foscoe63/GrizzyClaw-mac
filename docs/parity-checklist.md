# GrizzyClaw macOS (Swift) — parity with Python app

This checklist tracks feature parity between the **legacy Python / PyQt** app (`../GrizzyClaw`) and the **native Swift** app in this repository. Update statuses as you implement: `[ ]` not started · `[~]` partial · `[x]` done.

## Shell & platform

- [~] macOS 13+ app bundle (`.app`), menu bar, window lifecycle, quit handling — Xcode project + **GrizzyClaw** menu command “Open ~/.grizzyclaw in Finder” (⌘⇧J)
- [x] Single-instance lock (`~/.grizzyclaw/grizzyclaw-mac.lock` via `flock`)
- [ ] Dock / tray icon and “hide to tray” (if product requires it)
- [~] Config path parity: `GrizzyClawPaths` mirrors `~/.grizzyclaw/`; **`config.yaml` read** (subset via `UserConfigLoader` / Config tab); **`watchers/`** CRUD in **Watchers** tab (`FolderWatcherRecord` / `WatchersPersistence`)
- [~] Dark / light appearance (`theme` → `preferredColorScheme` where Light/Dark)

## Workspaces

- [~] Multiple named workspaces; load from `workspaces.json`; **sidebar selection persists `active_workspace_id`**. **Swift: New / Edit / Delete** workspaces (full JSON save via `WorkspaceIndexLoader.save`), plus **structured LLM fields** (llm_provider, llm_model, ollama_url) in Edit sheet
- [x] Baseline workspace + “return to baseline” shortcut (⌃⇧B)
- [ ] Workspace dialog: create, edit, delete, templates (if any)
- [ ] Per-workspace agent creation / LLM routing (match `WorkspaceManager` behavior)
- [~] Sidebar or equivalent: **NavigationSplitView** lists workspaces with Active / Baseline badges; reload toolbar button

## Chat & agent

- [~] Main chat UI: **`ChatPane`** + **`ChatSessionModel`**; **OpenAI-compatible SSE** (`OpenAICompatibleStreamClient`) with **`ChatParameterResolver`** + **`SessionTrim`** + **`RoutingExtras`** from `config.yaml`
- [~] Stream responses; **Stop** cancels the streaming `Task` (best-effort)
- [~] **Session persistence**: `~/.grizzyclaw/sessions/{workspaceId}_gui_user.json` (Python-compatible list JSON); honor **`session_persistence`** from config; restore on workspace switch; **Clear chat** removes file
- [x] New chat (archives previous), export conversation (Markdown/JSON), import conversation
- [x] Slash commands and command palette (⌘K palette, `/` commands in chat)
- [~] Tools / MCP / execution — native MCP client + internal grizzyclaw tools; Python `mcp_call_tool.py` fallback via `GRIZZYCLAW_MCP_USE_PYTHON=1`
- [~] Visual canvas: screenshots, A2UI, attachments (parity with `CanvasWidget` features you care about)
- [~] Swarm / multi-agent / sub-agents UI — embedded tabs + activity log

## Folder Watchers (automation)

- [x] List/create/edit/delete watcher definitions (**Watchers** tab, `WatcherStore`)
- [x] Storage compatibility with `~/.grizzyclaw/watchers/` JSON (same schema as Python `FolderWatcher`)
- [x] Native runtime: FSEvents, debounce, globs, convergence (`GrizzyClawFolderWatcherService`)
- [~] Enable/disable per workspace (`enable_folder_watchers` equivalent)
- [x] Manual “run once” and reload after edits

## Other dialogs & features (from Python main window)

- [x] Memory browser (embedded main window)
- [x] Scheduler (embedded; native cron + run history)
- [x] Built-in browser dialog (embedded)
- [x] Sessions (embedded)
- [x] Usage dashboard (embedded)
- [x] Swarm activity (embedded)
- [x] Sub-agents (embedded)
- [x] Conversation history (embedded)
- [~] Settings / preferences (`Ctrl+,` equivalent) — embedded + separate window
- [ ] Telegram integration (if required for parity)

## LLM & integrations

- [x] OpenAI-compatible, Ollama, LM Studio, LM Studio v1, Anthropic, OpenRouter, Cursor, OpenCode Zen, oMLX, vMLX, MLX
- [x] Secure credential storage (Keychain on macOS via GrizzyClawKeychain)
- [x] MCP client / tool discovery (native Swift runtime + Python fallback via GRIZZYCLAW_MCP_USE_PYTHON=1)
- [x] Orchestrator, Document Index, Local Models (MLX), global quick-prompt hotkey (Ctrl+Shift+Space)
- [x] Agent self-management tools (watchers, MCP servers, workspaces) with approval gating
- [x] Gmail and Google Calendar tools (OAuth loopback, Keychain)
- [x] Per-agent built-in filesystem and shell tools
- [~] Graph memory, Apple Music, Office extraction, image transforms, Maps write actions: not implemented (hidden or explicit error)

## Non-goals (explicit)

Document here anything the Swift app will **not** ship in v1 (e.g. embedded local Whisper, PyInstaller-only paths).

---

**Source of truth for behavior:** `../GrizzyClaw/grizzyclaw/` (especially `gui/main_window.py`, `agent/core.py`, `workspaces/`, `automation/`).
