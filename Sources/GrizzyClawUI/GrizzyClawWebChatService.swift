import Foundation
import GrizzyClawCore

/// WebChat REST backend using the same agent executor as the gateway.
public struct GrizzyClawWebChatService: WebChatServing {
    private let executor: GatewaySessionAgentExecutor
    private static let webChatUserId = "webchat_user"

    public init(executor: GatewaySessionAgentExecutor) {
        self.executor = executor
    }

    public func activeSessionId() async -> String? {
        guard let index = try? WorkspaceIndexLoader.load(from: GrizzyClawPaths.workspacesJSON) else {
            return nil
        }
        return index.activeWorkspaceId ?? index.workspaces.first?.id
    }

    public func history(sessionId: String) async throws -> [[String: String]] {
        let turns = try SessionPersistence.loadTurns(workspaceId: sessionId, userId: Self.webChatUserId)
        return turns.map { ["role": $0.role, "content": $0.content] }
    }

    public func send(sessionId: String, message: String) async throws -> String {
        try await executor.handleSessionsSend(
            sessionId: sessionId,
            userId: Self.webChatUserId,
            message: message
        )
    }
}
