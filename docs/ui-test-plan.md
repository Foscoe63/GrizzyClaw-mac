# UI-layer test coverage plan

## Current state
- 60 UI source files in `Sources/GrizzyClawUI/`
- 2 test files in `Tests/GrizzyClawUITests/`
- Test:source ratio ≈ 0.03

## Priority test targets

### P1 — Chat state machine
Files: `ChatSessionModel.swift`, `ChatPane.swift`, `AgentTurnExecutor.swift`
Scenarios:
- syncWorkspace loads persisted turns
- clearChat removes file when persistence is on
- newChatArchivingPrevious archives non-empty session
- importConversationViaPanel imports JSON and Markdown
- runTurnOnMessages handles streaming cancellation
- runTurnOnMessages handles direct scheduler actions

### P1 — Daemon bootstrap
Files: `GrizzyClawNativeDaemonBootstrap.swift`, `NativeDaemonLauncher.swift`
Scenarios:
- registerServicesIfNeeded is idempotent
- autoStartIfConfigured respects config flag
- discovery runs once when prefs.lastDiscovery is nil

### P2 — Workspace editor
Files: `WorkspaceFullEditorView.swift`
Scenarios:
- Save each tab produces expected config patch keys
- Duplicate workspace creates copy with new id
- Template save/load round-trip

### P2 — Store reloads
Files: `WorkspaceStore.swift`, `ScheduledTasksStore.swift`, `WatcherStore.swift`
Scenarios:
- reload picks up external disk changes
- move/delete updates index without crash

## Execution strategy
- Add one new test file per P1 scenario group
- Use `XCTest` with `@MainActor`
- Mock `UserConfigLoader` and `SessionPersistence` where needed
- Run via `./Scripts/test.sh --filter GrizzyClawUITests`
