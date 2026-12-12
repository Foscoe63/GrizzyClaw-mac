import Foundation

/// Resolve spawn targets against the Orchestrator allow-list and budgets.
public enum OrchestratorSpawnPolicy {
    public enum Rejection: Equatable, Sendable, Error {
        case permissionDenied
        case emptyPool
        case targetNotAllowed(String)
        case ramRefused(String)
        case parallelLimit(Int)

        public var message: String {
            switch self {
            case .permissionDenied:
                return "Orchestrator spawn permission is Deny. Enable it in Preferences → Orchestrator."
            case .emptyPool:
                return "Orchestrator spawn pool is empty. Add workspaces in Preferences → Orchestrator → Delegation."
            case .targetNotAllowed(let id):
                return "Workspace `\(id)` is not on the Orchestrator spawn allow-list."
            case .ramRefused(let reason):
                return reason
            case .parallelLimit(let limit):
                return "Orchestrator parallel spawn limit reached (\(limit)). Wait for a child to finish."
            }
        }
    }

    public struct Resolution: Sendable {
        public var workspaceId: String
        public var timeoutSeconds: Int
    }

    public static func resolveTargetWorkspaceId(
        requested: String?,
        currentWorkspaceId: String?,
        configuration: OrchestratorConfiguration = OrchestratorConfigurationStore.load()
    ) -> String? {
        let index = try? WorkspaceIndexLoader.load(from: GrizzyClawPaths.workspacesJSON)
        let workspaces = index?.workspaces ?? []

        func match(_ raw: String) -> String? {
            let needle = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !needle.isEmpty else { return nil }
            if let byId = workspaces.first(where: { $0.id.caseInsensitiveCompare(needle) == .orderedSame }) {
                return byId.id
            }
            if let byName = workspaces.first(where: { $0.name.caseInsensitiveCompare(needle) == .orderedSame }) {
                return byName.id
            }
            return nil
        }

        if let requested, let id = match(requested) { return id }
        if let currentWorkspaceId, let id = match(currentWorkspaceId) { return id }
        return currentWorkspaceId?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
    }

    public static func admit(
        workspaceId: String,
        activeSpawnCount: Int,
        configuration: OrchestratorConfiguration = OrchestratorConfigurationStore.load()
    ) -> Result<Resolution, Rejection> {
        if configuration.spawnPermission == .deny {
            return .failure(.permissionDenied)
        }
        if configuration.spawnPoolIsEmpty {
            return .failure(.emptyPool)
        }
        guard configuration.allowsSpawn(workspaceId: workspaceId) else {
            return .failure(.targetNotAllowed(workspaceId))
        }
        let budgets = configuration.budgets.normalized
        if activeSpawnCount >= budgets.maxParallelSpawns {
            return .failure(.parallelLimit(budgets.maxParallelSpawns))
        }
        let ram = OrchestratorRAMSafety.preflight(configuration: configuration, childCount: 1)
        if !ram.allowed {
            return .failure(.ramRefused(ram.reason))
        }
        return .success(Resolution(workspaceId: workspaceId, timeoutSeconds: budgets.maxElapsedSeconds))
    }
}

private extension String {
    var nilIfEmpty: String? {
        trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : self
    }
}
