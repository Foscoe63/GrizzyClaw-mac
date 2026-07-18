import Foundation

/// Handles `sessions_send` for the native in-app daemon (implemented in GrizzyClawAgent, registered at startup).
public protocol GatewaySessionSendExecuting: Sendable {
    /// Runs one agent turn; returns the final assistant text (may be empty).
    @MainActor func handleSessionsSend(sessionId: String, userId: String, message: String) async throws -> String
}
