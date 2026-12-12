import Foundation

/// Persistence for ``OrchestratorConfiguration`` at `orchestrator.json`.
public enum OrchestratorConfigurationStore {
    private final class Cache: @unchecked Sendable {
        let lock = NSLock()
        var value: OrchestratorConfiguration?
    }

    private static let cache = Cache()

    public static func load() -> OrchestratorConfiguration {
        cache.lock.lock()
        defer { cache.lock.unlock() }
        if let cached = cache.value { return cached }
        let loaded = loadFromDisk()
        cache.value = loaded
        return loaded
    }

    public static func save(_ configuration: OrchestratorConfiguration) {
        var next = configuration
        next.budgets = configuration.budgets.normalized
        if let temp = next.temperature {
            next.temperature = min(max(0, temp), 2)
        }
        if let tokens = next.maxTokens {
            next.maxTokens = min(max(1, tokens), 128_000)
        }
        cache.lock.lock()
        cache.value = next
        cache.lock.unlock()
        saveToDisk(next)
        GrizzyClawNotificationPosting.postOnMain(.grizzyClawOrchestratorDidChange)
    }

    /// Drop the in-memory cache (tests that flip `homeOverride`).
    public static func resetCacheForTests() {
        cache.lock.lock()
        cache.value = nil
        cache.lock.unlock()
    }

    /// One-time seed: every existing workspace joins the spawn pool.
    @discardableResult
    public static func seedExistingWorkspacesIfNeeded(_ workspaceIDs: [String]) -> OrchestratorConfiguration {
        var cfg = load()
        guard !cfg.didSeedExistingWorkspaces else { return cfg }
        let existing = Set(cfg.spawnableWorkspaceIDs)
        for id in workspaceIDs where !id.isEmpty && !existing.contains(id) {
            cfg.spawnableWorkspaceIDs.append(id)
        }
        cfg.didSeedExistingWorkspaces = true
        save(cfg)
        return cfg
    }

    /// Newly created workspaces join the spawn pool (removals still persist).
    @discardableResult
    public static func registerWorkspaceInSpawnPool(id: String) -> OrchestratorConfiguration {
        let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return load() }
        var cfg = load()
        if !cfg.spawnableWorkspaceIDs.contains(trimmed) {
            cfg.spawnableWorkspaceIDs.append(trimmed)
            save(cfg)
        }
        return cfg
    }

    /// Remove a workspace from the spawn allow-list (persists).
    @discardableResult
    public static func unregisterWorkspaceFromSpawnPool(id: String) -> OrchestratorConfiguration {
        let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
        var cfg = load()
        let before = cfg.spawnableWorkspaceIDs
        cfg.spawnableWorkspaceIDs.removeAll { $0 == trimmed }
        if cfg.spawnableWorkspaceIDs != before {
            save(cfg)
        }
        return cfg
    }

    private static func loadFromDisk() -> OrchestratorConfiguration {
        let url = GrizzyClawPaths.orchestratorJSON
        guard FileManager.default.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url)
        else {
            return .default
        }
        do {
            return try JSONDecoder().decode(OrchestratorConfiguration.self, from: data)
        } catch {
            GrizzyClawLog.error("orchestrator.json decode failed, using defaults: \(error.localizedDescription)")
            return .default
        }
    }

    private static func saveToDisk(_ configuration: OrchestratorConfiguration) {
        do {
            try GrizzyClawPaths.ensureUserDataDirectoryExists()
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(configuration)
            try data.write(to: GrizzyClawPaths.orchestratorJSON, options: .atomic)
        } catch {
            GrizzyClawLog.error("orchestrator.json save failed: \(error.localizedDescription)")
        }
    }
}
