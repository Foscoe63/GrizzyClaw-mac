import Foundation
import GrizzyClawAgent
import GrizzyClawCore

public struct FolderWatcherRunner: FolderWatcherRunning {
    private let executor: GatewaySessionAgentExecutor

    public init(executor: GatewaySessionAgentExecutor) {
        self.executor = executor
    }

    @MainActor
    public func runWatcher(_ watcher: FolderWatcherRecord, workspaceId: String) async throws -> String {
        let user = try UserConfigLoader.loadUserConfigIfPresent()
        let secrets = (try? UserConfigLoader.loadSecretsWithKeychain()) ?? .empty
        let routing = (try? UserConfigLoader.loadRoutingExtras()) ?? .default
        let index = try WorkspaceIndexLoader.load(from: GrizzyClawPaths.workspacesJSON)
        guard let ws = index.workspaces.first(where: { $0.id == workspaceId }) else {
            throw GrizzyClawScheduledTaskError.noWorkspaceConfigured
        }
        let message = watcher.instructions.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !message.isEmpty else { return "(no instructions)" }
        return try await AgentTurnExecutor.runTurn(
            sessionId: workspaceId,
            userId: "gui_user",
            userMessage: message,
            userSnap: user,
            routing: routing,
            secrets: secrets,
            workspace: ws,
            options: AgentTurnOptions(maxToolRounds: 12, toolGating: GrizzyClawAgentRuntime.sharedToolGating)
        )
    }
}
