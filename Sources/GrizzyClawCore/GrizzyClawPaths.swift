import Foundation

/// App data roots. New installs use Application Support; existing `~/.grizzyclaw` is copied once.
public enum GrizzyClawPaths {
    private final class HomeState: @unchecked Sendable {
        let lock = NSLock()
        var homeOverride: URL?
        var cachedResolvedHome: URL?
    }

    private static let homeState = HomeState()

    /// Test-only override. When set, skips Application Support resolution and legacy migration.
    public static var homeOverride: URL? {
        get {
            homeState.lock.lock()
            defer { homeState.lock.unlock() }
            return homeState.homeOverride
        }
        set {
            homeState.lock.lock()
            homeState.homeOverride = newValue
            homeState.cachedResolvedHome = nil
            homeState.lock.unlock()
        }
    }

    /// Legacy hidden folder (`~/.grizzyclaw`) from earlier builds.
    public static var legacyUserDataDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".grizzyclaw", isDirectory: true)
    }

    /// Native macOS home: `~/Library/Application Support/GrizzyClaw`.
    public static var applicationSupportDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support", isDirectory: true)
        return base.appendingPathComponent("GrizzyClaw", isDirectory: true)
    }

    /// Resolved app data root (`GRIZZYCLAW_HOME` → override → Application Support after migration).
    public static var userDataDirectory: URL {
        if let homeOverride { return homeOverride }
        if let env = ProcessInfo.processInfo.environment["GRIZZYCLAW_HOME"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !env.isEmpty
        {
            return URL(fileURLWithPath: (env as NSString).expandingTildeInPath, isDirectory: true)
        }
        homeState.lock.lock()
        defer { homeState.lock.unlock() }
        if let cached = homeState.cachedResolvedHome { return cached }
        let url = migrateLegacyHomeIfNeeded()
        homeState.cachedResolvedHome = url
        return url
    }

    /// Clears the resolved-home cache (tests only).
    public static func resetHomeCacheForTests() {
        homeState.lock.lock()
        homeState.cachedResolvedHome = nil
        homeState.lock.unlock()
    }

    /// User-facing path for Settings copy (never mention Python).
    public static var userDataDirectoryDisplay: String {
        userDataDirectory.path
    }

    /// Copies `~/.grizzyclaw` into Application Support when the native home is empty.
    @discardableResult
    public static func migrateLegacyHomeIfNeeded(
        fileManager: FileManager = .default,
        legacy: URL? = nil,
        destination: URL? = nil
    ) -> URL {
        let dest = destination ?? applicationSupportDirectory
        let src = legacy ?? legacyUserDataDirectory
        try? fileManager.createDirectory(at: dest, withIntermediateDirectories: true)
        let destHasFiles = ((try? fileManager.contentsOfDirectory(atPath: dest.path)) ?? [])
            .contains { !$0.hasPrefix(".") && $0 != "MIGRATED_TO_APPLICATION_SUPPORT.txt" }
        guard !destHasFiles else { return dest }
        var isDir: ObjCBool = false
        guard fileManager.fileExists(atPath: src.path, isDirectory: &isDir), isDir.boolValue else {
            return dest
        }
        if let items = try? fileManager.contentsOfDirectory(at: src, includingPropertiesForKeys: nil) {
            for item in items where item.lastPathComponent != "MIGRATED_TO_APPLICATION_SUPPORT.txt" {
                let target = dest.appendingPathComponent(item.lastPathComponent)
                if !fileManager.fileExists(atPath: target.path) {
                    try? fileManager.copyItem(at: item, to: target)
                }
            }
        }
        let note = """
        GrizzyClaw data moved to:
        \(dest.path)

        This folder is kept only as a pointer. You can delete it after confirming Settings → General.
        """
        try? note.write(
            to: src.appendingPathComponent("MIGRATED_TO_APPLICATION_SUPPORT.txt"),
            atomically: true,
            encoding: .utf8
        )
        return dest
    }

    /// `~/.grizzyclaw/config.yaml` — GUI load/save path (`get_config_path_for_app()`).
    public static var configYAML: URL {
        userDataDirectory.appendingPathComponent("config.yaml")
    }

    /// Built-in Orchestrator identity + delegation (`orchestrator.json`).
    public static var orchestratorJSON: URL {
        userDataDirectory.appendingPathComponent("orchestrator.json")
    }

    /// `~/.grizzyclaw/workspaces.json`
    public static var workspacesJSON: URL {
        userDataDirectory.appendingPathComponent("workspaces.json")
    }

    /// `~/.grizzyclaw/sessions/` — per-workspace chat JSON (`{workspaceId}_{userId}.json`, matches Python `AgentCore`).
    public static var sessionsDirectory: URL {
        userDataDirectory.appendingPathComponent("sessions", isDirectory: true)
    }

    /// `~/.grizzyclaw/workspace_templates.json`
    public static var workspaceTemplatesJSON: URL {
        userDataDirectory.appendingPathComponent("workspace_templates.json")
    }

    /// `~/.grizzyclaw/skill_marketplace.json` (Python `load_skill_marketplace` fallback).
    public static var skillMarketplaceJSON: URL {
        userDataDirectory.appendingPathComponent("skill_marketplace.json")
    }

    /// `~/.grizzyclaw/skills.json` — per-skill options (`load_user_skills` / `SkillConfigDialog` in Python).
    public static var skillsJSON: URL {
        userDataDirectory.appendingPathComponent("skills.json", isDirectory: false)
    }

    /// `~/.grizzyclaw/skills/` — locally installed custom skills (`SKILL.md` bundles).
    public static var skillsDirectory: URL {
        userDataDirectory.appendingPathComponent("skills", isDirectory: true)
    }

    /// `~/.grizzyclaw/osaurus_parity/` — persistence for Osaurus-ported tools (methods, todos, memory stubs).
    public static var osaurusParityDirectory: URL {
        userDataDirectory.appendingPathComponent("osaurus_parity", isDirectory: true)
    }

    /// Creates `osaurus_parity/` if needed.
    @discardableResult
    public static func ensureOsaurusParityDirectoryExists() throws -> URL {
        let url = osaurusParityDirectory
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// `~/.grizzyclaw/watchers/` — per-file watcher JSON (Python `watcher_store`).
    public static var watchersDirectory: URL {
        userDataDirectory.appendingPathComponent("watchers", isDirectory: true)
    }

    /// `~/.grizzyclaw/scheduled_tasks.json` — Python `AgentCore._scheduled_tasks_path()` / `SchedulerDialog`.
    public static var scheduledTasksJSON: URL {
        userDataDirectory.appendingPathComponent("scheduled_tasks.json")
    }

    /// `~/.grizzyclaw/scheduled_tasks_disabled.json` — task IDs disabled for cron (Swift sidecar; not in Python schema).
    public static var scheduledTasksDisabledJSON: URL {
        userDataDirectory.appendingPathComponent("scheduled_tasks_disabled.json")
    }

    /// `~/.grizzyclaw/scheduler_owner.json` — which process owns cron execution (Swift vs Python).
    public static var schedulerOwnerJSON: URL {
        userDataDirectory.appendingPathComponent("scheduler_owner.json")
    }

    /// `~/.grizzyclaw/scheduler_last_fire.json` — last cron fire instant per task (dedup across restarts).
    public static var schedulerLastFireJSON: URL {
        userDataDirectory.appendingPathComponent("scheduler_last_fire.json")
    }

    /// `~/.grizzyclaw/scheduled_runs/` — append-only scheduled task run history.
    public static var scheduledRunsDirectory: URL {
        userDataDirectory.appendingPathComponent("scheduled_runs", isDirectory: true)
    }

    /// `~/.grizzyclaw/daemon.sock` — Python `IPCServer` Unix socket when the background daemon is running.
    public static var daemonSocket: URL {
        userDataDirectory.appendingPathComponent("daemon.sock")
    }

    /// `~/.grizzyclaw/daemon_stderr.log` — Python daemon stderr redirect (troubleshooting).
    public static var daemonStderrLog: URL {
        userDataDirectory.appendingPathComponent("daemon_stderr.log")
    }

    /// `~/.grizzyclaw/triggers.json` — Python `automation.triggers.load_triggers` / `TriggersDialog`.
    public static var triggersJSON: URL {
        userDataDirectory.appendingPathComponent("triggers.json")
    }

    /// `~/.grizzyclaw/plugins/` — sandboxed CLI plugin executables or `.dylib` loaded via `GrizzyClawCLI plugin-host`.
    public static var pluginsDirectory: URL {
        userDataDirectory.appendingPathComponent("plugins", isDirectory: true)
    }

    /// `~/.grizzyclaw/telegram_chats.json` — local Telegram polling transcript for tools.
    public static var telegramChatLogJSON: URL {
        userDataDirectory.appendingPathComponent("telegram_chats.json")
    }

    /// `~/.grizzyclaw/skill_marketplace_stats.json` — local ratings / install counts.
    public static var skillMarketplaceStatsJSON: URL {
        userDataDirectory.appendingPathComponent("skill_marketplace_stats.json")
    }

    /// `~/.grizzyclaw/usage.jsonl` — per-turn provider/model token telemetry.
    public static var usageJSONL: URL {
        userDataDirectory.appendingPathComponent("usage.jsonl")
    }

    /// `~/.grizzyclaw/logs/grizzyclaw.log` — structured log export sink.
    public static var logFile: URL {
        userDataDirectory.appendingPathComponent("logs", isDirectory: true)
            .appendingPathComponent("grizzyclaw.log")
    }

    /// Creates the app data directory (and parents) if needed.
    @discardableResult
    public static func ensureUserDataDirectoryExists() throws -> URL {
        let url = userDataDirectory
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// `~/.grizzyclaw/artifacts/` — downloaded / shared chat artifacts.
    public static var artifactsDirectory: URL {
        userDataDirectory.appendingPathComponent("artifacts", isDirectory: true)
    }

    /// Ensures `sessions/` exists (Python `_sessions_dir()`).
    @discardableResult
    public static func ensureSessionsDirectoryExists() throws -> URL {
        let url = sessionsDirectory
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Ensures `artifacts/` exists for message-linked downloadables.
    @discardableResult
    public static func ensureArtifactsDirectoryExists() throws -> URL {
        let url = artifactsDirectory
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Ensures `skills/` exists for imported custom skills.
    @discardableResult
    public static func ensureSkillsDirectoryExists() throws -> URL {
        let url = skillsDirectory
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Ensures `watchers/` exists (Python `watcher_store.ensure_watchers_dir`).
    @discardableResult
    public static func ensureWatchersDirectoryExists() throws -> URL {
        let url = watchersDirectory
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// `~/.grizzyclaw/mlx_models/` — Hugging Face hub download root for bundled MLX models (mlx-swift-lm).
    public static var mlxModelsDirectory: URL {
        userDataDirectory.appendingPathComponent("mlx_models", isDirectory: true)
    }

    /// `~/.grizzyclaw/support/mcp-venv/bin/python` — Python 3.10+ venv with `mcp` for MCP helper scripts.
    public static var mcpPythonVenvExecutable: URL {
        userDataDirectory.appendingPathComponent("support/mcp-venv/bin/python", isDirectory: false)
    }

    /// Prefers the user MCP venv, then Homebrew/local `python3`. Override with `GRIZZYCLAW_MCP_PYTHON`.
    public static func resolveMCPPython3Executable() -> String {
        if let fromEnv = ProcessInfo.processInfo.environment["GRIZZYCLAW_MCP_PYTHON"],
            !fromEnv.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        {
            let expanded = (fromEnv as NSString).expandingTildeInPath
            if FileManager.default.isExecutableFile(atPath: expanded) { return expanded }
        }
        let venv = mcpPythonVenvExecutable.path
        if FileManager.default.isExecutableFile(atPath: venv) { return venv }
        for p in ["/opt/homebrew/bin/python3", "/usr/local/bin/python3", "/usr/bin/python3"]
        where FileManager.default.isExecutableFile(atPath: p) {
            return p
        }
        return "/usr/bin/python3"
    }

    /// Creates `mlx_models/` if needed.
    @discardableResult
    public static func ensureMLXModelsDirectoryExists() throws -> URL {
        let url = mlxModelsDirectory
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Resolves Hugging Face hub download root for MLX (`HubClient` cache under `hub/`, plus legacy `models/…`). Empty or nil `userConfiguredPath` uses ``mlxModelsDirectory``; otherwise expands `~` and ensures the directory exists.
    public static func mlxDownloadRoot(userConfiguredPath: String?) throws -> URL {
        let raw = userConfiguredPath?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let url: URL
        if raw.isEmpty {
            url = mlxModelsDirectory
        } else {
            let exp = (raw as NSString).expandingTildeInPath
            url = URL(fileURLWithPath: exp, isDirectory: true)
        }
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) {
            if !isDir.boolValue {
                throw NSError(
                    domain: "GrizzyClawPaths",
                    code: 1,
                    userInfo: [NSLocalizedDescriptionKey: "MLX models path is not a directory: \(url.path)"]
                )
            }
        }
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}

