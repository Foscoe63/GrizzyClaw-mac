import XCTest
import GrizzyClawCore
@testable import GrizzyClawAgent

final class OsaurusParityToolsTests: XCTestCase {
    func testSpawnSubagentRequiresPrompt() {
        let out = OsaurusParityToolHandlers.handle(
            tool: "spawn_subagent",
            arguments: [:],
            workspaceId: "ws-test"
        ) ?? ""
        XCTAssertTrue(ToolEnvelope.isFailure(out), out)
        XCTAssertTrue(out.contains("prompt"), out)
    }

    func testAllBundledInternalToolsIncludesOsaurusParityNames() {
        let names = Set(MCPToolsDiscoveryResult.allBundledInternalTools.map(\.name))
        XCTAssertTrue(names.contains("todo"))
        XCTAssertTrue(names.contains("complete"))
        XCTAssertTrue(names.contains("clarify"))
        XCTAssertTrue(names.contains("methods_save"))
        XCTAssertTrue(names.contains("methods_report"))
        XCTAssertTrue(names.contains("memory_search_working"))
        XCTAssertTrue(names.contains("memory_search_graph"))
        XCTAssertTrue(names.contains("spawn_subagent"))
    }

    func testTodoToolReturnsFailureWhenMarkdownMissing() {
        let config = UserConfigSnapshot(parsing: [:], configPath: URL(fileURLWithPath: "/tmp/grizzy-test-config.yaml"))
        let out = GrizzyClawInternalToolStubs.result(
            tool: "todo",
            arguments: [:],
            workspaceId: "ws-test",
            config: config
        )
        XCTAssertTrue(ToolEnvelope.isFailure(out), out)
        XCTAssertTrue(out.contains("invalid_args"), out)
        XCTAssertTrue(out.contains("markdown"), out)
    }

    func testTodoToolReturnsSuccessWhenMarkdownPresent() {
        let config = UserConfigSnapshot(parsing: [:], configPath: URL(fileURLWithPath: "/tmp/grizzy-test-config.yaml"))
        let out = GrizzyClawInternalToolStubs.result(
            tool: "todo",
            arguments: ["markdown": "- [ ] One thing"],
            workspaceId: "ws-test",
            config: config
        )
        XCTAssertTrue(ToolEnvelope.isSuccess(out), out)
    }

    func testShareArtifactWritesFileAndReturnsPath() throws {
        let name = "test-grizzy-\(UUID().uuidString.prefix(8)).txt"
        let out = try XCTUnwrap(
            OsaurusParityToolHandlers.handle(
                tool: "share_artifact",
                arguments: [
                    "content": "hello artifact",
                    "filename": name,
                    "description": "Test card",
                ],
                workspaceId: nil
            )
        )
        XCTAssertTrue(ToolEnvelope.isSuccess(out), out)
        let art = try XCTUnwrap(ChatArtifactExtractor.fromShareArtifactToolResult(out))
        XCTAssertEqual(art.title, "Test card")
        let path = try XCTUnwrap(art.filePath)
        XCTAssertTrue(FileManager.default.fileExists(atPath: path), path)
        XCTAssertEqual(try String(contentsOfFile: path, encoding: .utf8), "hello artifact")
        try? FileManager.default.removeItem(atPath: path)
    }
}
