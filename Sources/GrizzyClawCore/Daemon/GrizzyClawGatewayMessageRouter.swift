import Foundation

/// Parses session filenames `{workspaceId}_{userId}.json` (see ``SessionPersistence``).
public enum GatewaySessionIndex {
    public struct Row: Sendable, Equatable {
        public let sessionId: String
        public let userId: String
    }

    /// Lists non-archived session files in `~/.grizzyclaw/sessions/`.
    public static func listSessions() -> [Row] {
        let dir = GrizzyClawPaths.sessionsDirectory
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else {
            return []
        }
        var rows: [Row] = []
        rows.reserveCapacity(names.count)
        for name in names {
            guard name.hasSuffix(".json"), !name.contains("_archived_") else { continue }
            let base = String(name.dropLast(5))
            guard let split = splitSessionFilename(base) else { continue }
            rows.append(Row(sessionId: split.workspaceId, userId: split.userId))
        }
        rows.sort { a, b in
            if a.sessionId != b.sessionId { return a.sessionId < b.sessionId }
            return a.userId < b.userId
        }
        return rows
    }

    private static func splitSessionFilename(_ base: String) -> (workspaceId: String, userId: String)? {
        guard let idx = base.lastIndex(of: "_") else { return nil }
        let ws = String(base[..<idx])
        let user = String(base[base.index(after: idx)...])
        guard !ws.isEmpty, !user.isEmpty else { return nil }
        return (ws, user)
    }
}

/// JSON gateway protocol handled by the native daemon (matches ``GatewaySessionsClient``).
public struct GrizzyClawGatewayMessageRouter {
    public var gatewayAuthToken: String?
    public var sessionSendExecutor: (any GatewaySessionSendExecuting)?

    public init(gatewayAuthToken: String? = nil, sessionSendExecutor: (any GatewaySessionSendExecuting)? = nil) {
        self.gatewayAuthToken = gatewayAuthToken
        self.sessionSendExecutor = sessionSendExecutor
    }

    public enum RouteResult {
        case reply([String: Any])
        case error(String)
    }

    public func route(_ message: [String: Any]) async -> RouteResult {
        let type = message["type"] as? String ?? ""
        switch type {
        case "get_sessions":
            let rows = GatewaySessionIndex.listSessions()
            let sessions = rows.map { ["session_id": $0.sessionId, "user_id": $0.userId] }
            return .reply(["type": "sessions", "sessions": sessions])

        case "get_subagents":
            let state = await GrizzyClawSubagentRegistry.shared.gatewayState()
            return .reply(state.asDictionary)

        case "subagents_kill":
            if let authErr = verifyAuth(message) { return .error(authErr) }
            let runId = (message["run_id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !runId.isEmpty else { return .error("run_id required") }
            let ok = await GrizzyClawSubagentRegistry.shared.kill(runId: runId)
            guard ok else { return .error("Unknown run_id: \(runId)") }
            return .reply(["type": "subagents_kill_result"])

        case "swarm_history":
            let limit = (message["limit"] as? Int) ?? 50
            let lines = GrizzyClawSwarmActivityStore.recentLines(limit: limit)
            return .reply(["type": "swarm_history", "lines": lines])

        case "sessions_history":
            guard let sessionId = message["session_id"] as? String, !sessionId.isEmpty else {
                return .error("session_id required")
            }
            let userId = (message["user_id"] as? String) ?? SessionPersistence.defaultUserId
            let turns: [PersistedChatTurn]
            do {
                turns = try SessionPersistence.loadTurns(workspaceId: sessionId, userId: userId)
            } catch {
                return .error(error.localizedDescription)
            }
            let history = turns.map { ["role": $0.role, "content": $0.content] }
            return .reply(["type": "session_history", "history": history])

        case "sessions_send":
            if let authErr = verifyAuth(message) { return .error(authErr) }
            guard let sessionId = message["session_id"] as? String, !sessionId.isEmpty else {
                return .error("session_id required")
            }
            let userId = (message["user_id"] as? String) ?? SessionPersistence.defaultUserId
            guard let text = message["message"] as? String else {
                return .error("message required")
            }
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                return .reply(["type": "sessions_send_result"])
            }
            guard let executor = sessionSendExecutor else {
                return .error("Agent executor not registered (restart the app)")
            }
            do {
                _ = try await executor.handleSessionsSend(sessionId: sessionId, userId: userId, message: trimmed)
                GrizzyClawSwarmActivityStore.appendLine("[\(sessionId)] user: \(String(trimmed.prefix(120)))")
                return .reply(["type": "sessions_send_result"])
            } catch {
                return .error(error.localizedDescription)
            }

        case "canvas_update":
            return handleCanvasUpdate(message)

        default:
            return .error("Unknown message type: \(type)")
        }
    }

    private func verifyAuth(_ message: [String: Any]) -> String? {
        let expected = gatewayAuthToken?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !expected.isEmpty else { return nil }
        let provided = (message["token"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if provided == expected { return nil }
        return "Invalid gateway auth token"
    }

    private func handleCanvasUpdate(_ message: [String: Any]) -> RouteResult {
        guard let rows = message["rows"] as? [[String: Any]] else {
            return .error("canvas_update requires `rows`")
        }

        let items: [CanvasRowRelay] = rows.compactMap { row in
            guard let rawKind = row["kind"] as? String,
                  let kind = CanvasRowRelay.Kind(rawValue: rawKind),
                  let value = row["value"] as? String,
                  !value.isEmpty else { return nil }
            let id = row["id"] as? String ?? UUID().uuidString
            return CanvasRowRelay(id: id, kind: kind, value: value)
        }

        return .reply([
            "type": "canvas_update_result",
            "received_rows": items.count,
            "accepted": items.count == rows.count,
        ])
    }
}
