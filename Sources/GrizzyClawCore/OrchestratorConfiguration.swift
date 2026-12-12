import Foundation

public extension Notification.Name {
    /// Posted after `orchestrator.json` is saved.
    static let grizzyClawOrchestratorDidChange = Notification.Name("GrizzyClaw.orchestratorDidChange")
    /// Posted after `config.yaml` is patched by the Orchestrator apply tool.
    static let grizzyClawConfigYAMLDidChange = Notification.Name("GrizzyClaw.configYAMLDidChange")
}

/// Permission for Orchestrator-spawned helper jobs.
public enum OrchestratorPermissionPolicy: String, Codable, CaseIterable, Sendable {
    case ask
    case deny
    case alwaysAllow = "always_allow"

    public var displayName: String {
        switch self {
        case .ask: return "Ask"
        case .deny: return "Deny"
        case .alwaysAllow: return "Always Allow"
        }
    }
}

/// Child-tool grant for spawn runs (text-only vs read vs full workspace tools).
public enum OrchestratorSpawnToolAccess: String, Codable, CaseIterable, Sendable {
    case none
    case read
    case full

    public var displayName: String {
        switch self {
        case .none: return "Text only"
        case .read: return "Read tools"
        case .full: return "Full tools"
        }
    }
}

/// Budgets applied to each Orchestrator-spawned child.
public struct OrchestratorBudgets: Codable, Equatable, Sendable {
    public var maxChildTokens: Int
    public var maxChildTurns: Int
    public var maxChildToolCalls: Int
    public var maxElapsedSeconds: Int
    public var maxParallelSpawns: Int

    public init(
        maxChildTokens: Int = 8192,
        maxChildTurns: Int = 8,
        maxChildToolCalls: Int = 16,
        maxElapsedSeconds: Int = 120,
        maxParallelSpawns: Int = 3
    ) {
        self.maxChildTokens = maxChildTokens
        self.maxChildTurns = maxChildTurns
        self.maxChildToolCalls = maxChildToolCalls
        self.maxElapsedSeconds = maxElapsedSeconds
        self.maxParallelSpawns = maxParallelSpawns
    }

    public var normalized: OrchestratorBudgets {
        OrchestratorBudgets(
            maxChildTokens: min(max(256, maxChildTokens), 128_000),
            maxChildTurns: min(max(1, maxChildTurns), 64),
            maxChildToolCalls: min(max(1, maxChildToolCalls), 128),
            maxElapsedSeconds: min(max(0, maxElapsedSeconds), 3600),
            maxParallelSpawns: min(max(1, maxParallelSpawns), 16)
        )
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        maxChildTokens = try c.decodeIfPresent(Int.self, forKey: .maxChildTokens) ?? 8192
        maxChildTurns = try c.decodeIfPresent(Int.self, forKey: .maxChildTurns) ?? 8
        maxChildToolCalls = try c.decodeIfPresent(Int.self, forKey: .maxChildToolCalls) ?? 16
        maxElapsedSeconds = try c.decodeIfPresent(Int.self, forKey: .maxElapsedSeconds) ?? 120
        maxParallelSpawns = try c.decodeIfPresent(Int.self, forKey: .maxParallelSpawns) ?? 3
    }
}

/// Built-in GrizzyClaw Orchestrator: identity, generation, and delegation policy.
///
/// Mirrors Osaurus `DefaultAgentConfiguration` + main-chat `SubagentConfiguration`,
/// persisted separately from `config.yaml` so Preferences Save cannot clobber it.
public struct OrchestratorConfiguration: Codable, Equatable, Sendable {
    public var displayName: String?
    public var systemPrompt: String
    public var temperature: Double?
    public var maxTokens: Int?
    public var disableTools: Bool

    public var imageDelegationEnabled: Bool
    public var appleScriptDelegationEnabled: Bool

    /// Allow-list of workspaces the Orchestrator may spawn. Empty after the user
    /// clears it keeps agent-spawn unavailable.
    public var spawnableWorkspaceIDs: [String]
    /// Explicit local/cloud model ids the Orchestrator may name as spawn targets.
    public var spawnableModelNames: [String]
    public var spawnPermission: OrchestratorPermissionPolicy
    public var budgets: OrchestratorBudgets
    public var spawnToolAccess: OrchestratorSpawnToolAccess

    public var localHandoffEnabled: Bool
    public var ramSafetyPreflightEnabled: Bool
    public var coexistenceEnabled: Bool

    /// True after the one-time seed of existing workspaces into the spawn pool.
    public var didSeedExistingWorkspaces: Bool

    public init(
        displayName: String? = nil,
        systemPrompt: String = "",
        temperature: Double? = nil,
        maxTokens: Int? = nil,
        disableTools: Bool = false,
        imageDelegationEnabled: Bool = false,
        appleScriptDelegationEnabled: Bool = false,
        spawnableWorkspaceIDs: [String] = [],
        spawnableModelNames: [String] = [],
        spawnPermission: OrchestratorPermissionPolicy = .ask,
        budgets: OrchestratorBudgets = OrchestratorBudgets(),
        spawnToolAccess: OrchestratorSpawnToolAccess = .none,
        localHandoffEnabled: Bool = true,
        ramSafetyPreflightEnabled: Bool = true,
        coexistenceEnabled: Bool = false,
        didSeedExistingWorkspaces: Bool = false
    ) {
        self.displayName = displayName
        self.systemPrompt = systemPrompt
        self.temperature = temperature
        self.maxTokens = maxTokens
        self.disableTools = disableTools
        self.imageDelegationEnabled = imageDelegationEnabled
        self.appleScriptDelegationEnabled = appleScriptDelegationEnabled
        self.spawnableWorkspaceIDs = spawnableWorkspaceIDs
        self.spawnableModelNames = spawnableModelNames
        self.spawnPermission = spawnPermission
        self.budgets = budgets
        self.spawnToolAccess = spawnToolAccess
        self.localHandoffEnabled = localHandoffEnabled
        self.ramSafetyPreflightEnabled = ramSafetyPreflightEnabled
        self.coexistenceEnabled = coexistenceEnabled
        self.didSeedExistingWorkspaces = didSeedExistingWorkspaces
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        displayName = try c.decodeIfPresent(String.self, forKey: .displayName)
        systemPrompt = try c.decodeIfPresent(String.self, forKey: .systemPrompt) ?? ""
        temperature = try c.decodeIfPresent(Double.self, forKey: .temperature)
        maxTokens = try c.decodeIfPresent(Int.self, forKey: .maxTokens)
        disableTools = try c.decodeIfPresent(Bool.self, forKey: .disableTools) ?? false
        imageDelegationEnabled = try c.decodeIfPresent(Bool.self, forKey: .imageDelegationEnabled) ?? false
        appleScriptDelegationEnabled = try c.decodeIfPresent(Bool.self, forKey: .appleScriptDelegationEnabled) ?? false
        spawnableWorkspaceIDs = try c.decodeIfPresent([String].self, forKey: .spawnableWorkspaceIDs) ?? []
        spawnableModelNames = try c.decodeIfPresent([String].self, forKey: .spawnableModelNames) ?? []
        spawnPermission = (try? c.decodeIfPresent(OrchestratorPermissionPolicy.self, forKey: .spawnPermission)) ?? .ask
        budgets = (try? c.decodeIfPresent(OrchestratorBudgets.self, forKey: .budgets)) ?? OrchestratorBudgets()
        spawnToolAccess = (try? c.decodeIfPresent(OrchestratorSpawnToolAccess.self, forKey: .spawnToolAccess)) ?? .none
        localHandoffEnabled = try c.decodeIfPresent(Bool.self, forKey: .localHandoffEnabled) ?? true
        ramSafetyPreflightEnabled = try c.decodeIfPresent(Bool.self, forKey: .ramSafetyPreflightEnabled) ?? true
        coexistenceEnabled = try c.decodeIfPresent(Bool.self, forKey: .coexistenceEnabled) ?? false
        didSeedExistingWorkspaces = try c.decodeIfPresent(Bool.self, forKey: .didSeedExistingWorkspaces) ?? false
    }

    public static let `default` = OrchestratorConfiguration()

    public static let builtInDisplayName = "GrizzyClaw"

    /// Trimmed custom name, or `nil` when the built-in name should be used.
    public var resolvedDisplayName: String? {
        guard let name = displayName?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else {
            return nil
        }
        return name
    }

    public var effectiveDisplayName: String {
        resolvedDisplayName ?? Self.builtInDisplayName
    }

    public var spawnPoolIsEmpty: Bool {
        spawnableWorkspaceIDs.isEmpty && spawnableModelNames.isEmpty
    }

    public func allowsSpawn(workspaceId: String) -> Bool {
        let id = workspaceId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else { return false }
        return spawnableWorkspaceIDs.contains(id)
    }
}
