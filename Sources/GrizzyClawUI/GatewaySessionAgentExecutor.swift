import Foundation
import GrizzyClawAgent
import GrizzyClawCore
import GrizzyClawMLX

/// Headless agent turn for gateway `sessions_send` (shared loop with chat via ``AgentTurnExecutor``).
public struct GatewaySessionAgentExecutor: GatewaySessionSendExecuting, @unchecked Sendable {
    private let toolGating: AgentToolGating?

    public init(toolGating: AgentToolGating? = nil) {
        self.toolGating = toolGating
    }

    @MainActor
    public func handleSessionsSend(sessionId: String, userId: String, message: String) async throws -> String {
        let secrets = (try? UserConfigLoader.loadSecretsWithKeychain()) ?? .empty
        let user = try UserConfigLoader.loadUserConfigIfPresent()
        let routing = (try? UserConfigLoader.loadRoutingExtras()) ?? .default

        let index = try WorkspaceIndexLoader.load(from: GrizzyClawPaths.workspacesJSON)
        guard let ws = index.workspaces.first(where: { $0.id == sessionId }) else {
            throw GatewaySessionAgentError.workspaceNotFound(sessionId)
        }

        do {
            return try await AgentTurnExecutor.runTurn(
                sessionId: sessionId,
                userId: userId,
                userMessage: message,
                userSnap: user,
                routing: routing,
                secrets: secrets,
                workspace: ws,
                options: AgentTurnOptions(maxToolRounds: 12, toolGating: toolGating)
            )
        } catch {
            throw GatewaySessionAgentError.resolution(error.localizedDescription)
        }
    }
}

public enum GatewaySessionAgentError: LocalizedError, Sendable {
    case workspaceNotFound(String)
    case resolution(String)
    case llm(String)

    public var errorDescription: String? {
        switch self {
        case .workspaceNotFound(let id):
            return "Workspace not found for session_id: \(id)"
        case .resolution(let msg):
            return msg
        case .llm(let msg):
            return msg
        }
    }
}
