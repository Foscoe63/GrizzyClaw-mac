import Foundation
@testable import GrizzyClawCore
import Testing

@Test func gatewaySessionIndexParsesFilenames() {
    let rows = GatewaySessionIndex.listSessions()
    #expect(rows.allSatisfy { !$0.sessionId.isEmpty && !$0.userId.isEmpty })
}

@Test func gatewayRouterGetSessions() async {
    let router = GrizzyClawGatewayMessageRouter()
    let result = await router.route(["type": "get_sessions"])
    guard case .reply(let payload) = result else {
        Issue.record("expected reply")
        return
    }
    #expect(payload["type"] as? String == "sessions")
    #expect(payload["sessions"] is [[String: Any]])
}

@Test func gatewayRouterSessionsHistoryMissingId() async {
    let router = GrizzyClawGatewayMessageRouter()
    let result = await router.route(["type": "sessions_history"])
    guard case .error(let msg) = result else {
        Issue.record("expected error")
        return
    }
    #expect(msg.contains("session_id"))
}

@Test func gatewayRouterAuthRejectsBadToken() async {
    let router = GrizzyClawGatewayMessageRouter(gatewayAuthToken: "secret")
    let result = await router.route([
        "type": "sessions_send",
        "session_id": "ws1",
        "message": "hi",
    ])
    guard case .error(let msg) = result else {
        Issue.record("expected auth error")
        return
    }
    #expect(msg.contains("token"))
}

struct StubExecutor: GatewaySessionSendExecuting {
    @MainActor func handleSessionsSend(sessionId: String, userId: String, message: String) async throws -> String {
        "stub reply"
    }
}

@Test func gatewayRouterGetSubagentsWhenExecutorRegistered() async {
    let stub = StubExecutor()
    await GrizzyClawSubagentRegistry.shared.setExecutor(stub)
    let router = GrizzyClawGatewayMessageRouter(sessionSendExecutor: stub)
    let result = await router.route(["type": "get_subagents"])
    guard case .reply(let payload) = result else {
        Issue.record("expected reply")
        return
    }
    #expect(payload["type"] as? String == "subagents_state")
    #expect(payload["registry_available"] as? Bool == true)
}

@Test func gatewayRouterSessionsSendWithExecutor() async {
    let router = GrizzyClawGatewayMessageRouter(sessionSendExecutor: StubExecutor())
    let result = await router.route([
        "type": "sessions_send",
        "session_id": "ws1",
        "user_id": "gui_user",
        "message": "hello",
    ])
    guard case .reply(let payload) = result else {
        Issue.record("expected reply")
        return
    }
    #expect(payload["type"] as? String == "sessions_send_result")
}
