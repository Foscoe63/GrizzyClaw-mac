import GrizzyClawAgent
import GrizzyClawCore
import XCTest

@MainActor
final class AgentToolGatingTests: XCTestCase {
    func testDisabledToolMessageFormat() {
        let msg = AgentToolGatingMessages.disabledToolResult(canonMcp: "ddg-search", canonTool: "search")
        XCTAssertTrue(msg.contains("ddg-search.search"))
        XCTAssertTrue(msg.contains(AgentToolGatingMessages.disabledInSession))
    }

    func testMockGatingBlocksDisabledTool() {
        let gating = MockAgentToolGating()
        gating.setToolEnabled(server: "test-server", tool: "run", enabled: false)
        XCTAssertFalse(gating.isToolOn(server: "test-server", tool: "run"))
        XCTAssertTrue(gating.isToolOn(server: "test-server", tool: "other"))
    }

    func testHeadlessGatingSkipsDisabledToolCall() {
        let gating = MockAgentToolGating()
        gating.setToolEnabled(server: "srv", tool: "tool", enabled: false)
        let blocked = !gating.isToolOn(server: "srv", tool: "tool")
        XCTAssertTrue(blocked)
        if blocked {
            let result = AgentToolGatingMessages.disabledToolResult(canonMcp: "srv", canonTool: "tool")
            XCTAssertTrue(result.contains("Tool disabled"))
        }
    }
}

@MainActor
private final class MockAgentToolGating: AgentToolGating {
    private var switches: [String: Bool] = [:]
    var lastDiscovery: MCPToolsDiscoveryResult?

    func isToolOn(server: String, tool: String) -> Bool {
        switches["\(server)\u{1E}\(tool)"] ?? true
    }

    func resolvedMcpToolPair(modelMcp: String, modelTool: String) -> (String, String) {
        (modelMcp, modelTool)
    }

    func applyDiscovery(_ discovery: MCPToolsDiscoveryResult) {
        lastDiscovery = discovery
    }

    func setToolEnabled(server: String, tool: String, enabled: Bool) {
        switches["\(server)\u{1E}\(tool)"] = enabled
    }
}
