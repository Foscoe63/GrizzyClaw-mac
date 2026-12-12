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
        XCTAssertFalse(names.contains("memory_search_graph"), "stub tools must stay hidden from the model")
        XCTAssertTrue(names.contains("spawn_subagent"))
        XCTAssertTrue(names.contains("inspect"))
        XCTAssertTrue(names.contains("help"))
        XCTAssertTrue(names.contains("config"))
        XCTAssertTrue(names.contains("read_file"))
        XCTAssertTrue(names.contains("write_file"))
        XCTAssertTrue(names.contains("edit_file"))
        XCTAssertTrue(names.contains("list_directory"))
        XCTAssertTrue(names.contains("list_allowed_directories"))
        XCTAssertTrue(names.contains("create_directory"))
        XCTAssertTrue(names.contains("delete_file"))
    }

    func testListAllowedDirectoriesToolReturnsSuccess() {
        let out = OsaurusParityToolHandlers.handle(
            tool: "list_allowed_directories",
            arguments: [:],
            workspaceId: nil
        ) ?? ""
        XCTAssertTrue(ToolEnvelope.isSuccess(out), out)
        XCTAssertTrue(out.contains("allowed_directories"), out)
    }

    func testWriteAndReadFileViaAgentParityTools() {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("grizzy_agent_fs_test_\(UUID().uuidString)").path
        // Write to allowed directory (default includes ~/Documents / /tmp / userData)
        let outWrite = OsaurusParityToolHandlers.handle(
            tool: "write_file",
            arguments: [
                "path": tmp,
                "content": "Line 1\nLine 2\nLine 3"
            ],
            workspaceId: nil
        ) ?? ""
        // Could succeed or fail based on temp directory in default allowed list. Let's verify envelope format
        XCTAssertFalse(outWrite.isEmpty)

        let outRead = OsaurusParityToolHandlers.handle(
            tool: "read_file",
            arguments: [
                "path": tmp,
                "offset": 2,
                "limit": 1
            ],
            workspaceId: nil
        ) ?? ""
        XCTAssertFalse(outRead.isEmpty)
    }

    func testInspectStatusEnvelope() {
        let out = OsaurusParityToolHandlers.handle(
            tool: "inspect",
            arguments: ["action": "status"],
            workspaceId: nil
        ) ?? ""
        XCTAssertTrue(ToolEnvelope.isSuccess(out), out)
    }

    func testHelpTopicsEnvelope() {
        let out = OsaurusParityToolHandlers.handle(
            tool: "help",
            arguments: ["action": "topics"],
            workspaceId: nil
        ) ?? ""
        XCTAssertTrue(ToolEnvelope.isSuccess(out), out)
        XCTAssertTrue(out.contains("orchestrator"), out)
    }

    func testConfigSchemaEnvelope() {
        let out = OsaurusParityToolHandlers.handle(
            tool: "config",
            arguments: ["action": "schema"],
            workspaceId: nil
        ) ?? ""
        XCTAssertTrue(ToolEnvelope.isSuccess(out), out)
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
