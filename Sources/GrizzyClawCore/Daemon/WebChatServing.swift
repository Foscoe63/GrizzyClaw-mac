import Foundation

/// WebChat HTTP API backend (`/api/webchat/*`), implemented in GrizzyClawUI.
public protocol WebChatServing: Sendable {
    func activeSessionId() async -> String?
    func history(sessionId: String) async throws -> [[String: String]]
    func send(sessionId: String, message: String) async throws -> String
}
