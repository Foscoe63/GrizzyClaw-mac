import Foundation
import GrizzyClawAgent
import GrizzyClawCore

public struct FolderWatcherRunner: FolderWatcherRunning {
    private let executor: GatewaySessionAgentExecutor

    public init(executor: GatewaySessionAgentExecutor) {
        self.executor = executor
    }

    @MainActor
    public func runWatcher(
        _ watcher: FolderWatcherRecord,
        workspaceId: String,
        changedPaths: [String]
    ) async throws -> String {
        let user = try UserConfigLoader.loadUserConfigIfPresent()
        let secrets = (try? UserConfigLoader.loadSecretsWithKeychain()) ?? .empty
        let routing = (try? UserConfigLoader.loadRoutingExtras()) ?? .default
        let index = try WorkspaceIndexLoader.load(from: GrizzyClawPaths.workspacesJSON)
        guard let ws = index.workspaces.first(where: { $0.id == workspaceId }) else {
            throw GrizzyClawScheduledTaskError.noWorkspaceConfigured
        }

        let message = FolderWatcherPromptBuilder.userMessage(
            watcher: watcher,
            changedPaths: changedPaths,
            manual: changedPaths.isEmpty
        )
        guard !watcher.instructions.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return "(no instructions)"
        }

        let gating = GrizzyClawAgentRuntime.sharedToolGating
        if gating?.lastDiscovery == nil {
            GrizzyClawLog.info("watcher run \(watcher.id): warming MCP tool discovery")
            if let discovery = try? await MCPToolsDiscovery.discover(mcpServersFile: user.mcpServersFile) {
                gating?.applyDiscovery(discovery)
            }
        }

        // Isolated session per watcher — do not reuse the GUI chat transcript.
        let sessionUserId = "watcher_\(watcher.id)"

        return try await AgentTurnExecutor.runTurn(
            sessionId: workspaceId,
            userId: sessionUserId,
            userMessage: message,
            userSnap: user,
            routing: routing,
            secrets: secrets,
            workspace: ws,
            options: AgentTurnOptions(
                maxToolRounds: 12,
                toolGating: gating,
                reusePersistedSession: false
            )
        )
    }
}
