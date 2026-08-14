import GrizzyClawCore
import XCTest

final class MCPToolArgumentDefaultsTests: XCTestCase {
    func testGetToolDefinitionsDefaultsNamesToStar() {
        let out = MCPToolArgumentDefaults.applyingDefaults(tool: "get_tool_definitions", arguments: [:])
        XCTAssertEqual(out["names"] as? [String], ["*"])
    }

    func testGetToolDefinitionsKeepsExplicitNames() {
        let out = MCPToolArgumentDefaults.applyingDefaults(
            tool: "get_tool_definitions",
            arguments: ["names": ["calendar_*"]]
        )
        XCTAssertEqual(out["names"] as? [String], ["calendar_*"])
    }

    func testGetToolDefinitionsCoercesStringNames() {
        let out = MCPToolArgumentDefaults.applyingDefaults(
            tool: "Get_Tool_Definitions",
            arguments: ["names": "*"]
        )
        XCTAssertEqual(out["names"] as? [String], ["*"])
    }

    func testOtherToolsUnchanged() {
        let args: [String: Any] = ["query": "hello"]
        let out = MCPToolArgumentDefaults.applyingDefaults(tool: "search", arguments: args)
        XCTAssertEqual(out["query"] as? String, "hello")
        XCTAssertNil(out["names"])
    }
}
