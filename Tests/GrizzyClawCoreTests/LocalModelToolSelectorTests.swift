import XCTest
@testable import GrizzyClawCore

final class LocalModelToolSelectorTests: XCTestCase {
    private func discovery() -> MCPToolsDiscoveryResult {
        var tools = (0..<100).map { MCPToolDescriptor(name: "plugin_tool_\($0)", description: "x") }
        tools += ["gmail_search", "calendar_list", "shell_exec", "complete", "capabilities_search"]
            .map { MCPToolDescriptor(name: $0, description: "x") }
        return MCPToolsDiscoveryResult(servers: ["grizzyclaw": tools], errorMessage: nil)
    }

    private func names(_ d: MCPToolsDiscoveryResult) -> Set<String> {
        Set(d.servers.values.flatMap { $0.map(\.name) })
    }

    func testSmallListIsUntouched() {
        let d = MCPToolsDiscoveryResult(servers: ["s": [MCPToolDescriptor(name: "a", description: "")]], errorMessage: nil)
        XCTAssertEqual(names(LocalModelToolSelector.select(from: d, userMessage: "hi")), ["a"])
    }

    func testKeepsCoreAndTrimsRest() {
        let n = names(LocalModelToolSelector.select(from: discovery(), userMessage: "Say hi"))
        XCTAssertTrue(n.contains("complete") && n.contains("capabilities_search"))
        XCTAssertFalse(n.contains("gmail_search"))
        XCTAssertLessThan(n.count, 10)
    }

    func testSynonymSelectsGmail() {
        let n = names(LocalModelToolSelector.select(from: discovery(), userMessage: "check my email inbox"))
        XCTAssertTrue(n.contains("gmail_search"))
        XCTAssertFalse(n.contains("shell_exec"))
    }

    func testUsedToolsStayAvailable() {
        let n = names(LocalModelToolSelector.select(
            from: discovery(), userMessage: "thanks", usedToolNames: ["shell_exec"]))
        XCTAssertTrue(n.contains("shell_exec"))
    }
}
