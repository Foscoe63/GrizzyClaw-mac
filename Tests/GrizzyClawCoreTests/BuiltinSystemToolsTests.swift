import XCTest
@testable import GrizzyClawCore

final class BuiltinSystemToolsTests: XCTestCase {
    private var dir: URL!
    private var cfg: UserConfigSnapshot!

    override func setUp() {
        super.setUp()
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("bst-\(UUID().uuidString)").resolvingSymlinksInPath()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var c = UserConfigSnapshot.empty
        c.allowedDirectories = [dir.path]
        cfg = c
    }

    override func tearDown() { try? FileManager.default.removeItem(at: dir); super.tearDown() }

    func testPerAgentFlagsDefaultsAndOverrides() {
        XCTAssertTrue(BuiltinSystemTools.isAllowed(tool: "read_file", config: nil))
        XCTAssertFalse(BuiltinSystemTools.isAllowed(tool: "shell_exec", config: nil))
        let on: JSONValue = .object([BuiltinSystemTools.shellKey: .bool(true), BuiltinSystemTools.filesystemKey: .bool(false)])
        XCTAssertTrue(BuiltinSystemTools.isAllowed(tool: "shell_exec", config: on))
        XCTAssertFalse(BuiltinSystemTools.isAllowed(tool: "write_file", config: on))
        XCTAssertTrue(BuiltinSystemTools.isAllowed(tool: "create_scheduled_task", config: on))
    }

    func testDiscoveryFilterHidesDisabledTools() {
        let disc = MCPToolsDiscoveryResult(servers: [:], errorMessage: nil).mergingPythonInternalTools()
        let names = Set(disc.filteredByBuiltinToolFlags(workspaceConfig: nil).servers["grizzyclaw"]?.map(\.name) ?? [])
        XCTAssertFalse(names.contains("shell_exec"))
        XCTAssertTrue(names.contains("search_files"))
        let on: JSONValue = .object([BuiltinSystemTools.shellKey: .bool(true)])
        let names2 = Set(disc.filteredByBuiltinToolFlags(workspaceConfig: on).servers["grizzyclaw"]?.map(\.name) ?? [])
        XCTAssertTrue(names2.contains("shell_exec"))
    }

    func testShellRunsInAllowedDirAndRejectsOutside() {
        let r = BuiltinShellService.run(command: "echo hi", cwd: dir.path, timeoutSeconds: 5, config: cfg)
        XCTAssertEqual(r["ok"] as? Bool, true)
        XCTAssertTrue((r["output"] as? String ?? "").contains("hi"))
        XCTAssertEqual(BuiltinShellService.run(command: "pwd", cwd: "/etc", timeoutSeconds: 5, config: cfg)["ok"] as? Bool, false)
    }

    func testShellBlocksAndTimesOut() {
        XCTAssertEqual(BuiltinShellService.run(command: "sudo ls", cwd: dir.path, timeoutSeconds: 5, config: cfg)["ok"] as? Bool, false)
        let r = BuiltinShellService.run(command: "sleep 5", cwd: dir.path, timeoutSeconds: 1, config: cfg)
        XCTAssertEqual(r["ok"] as? Bool, false)
        XCTAssertNotNil(r["error"])
    }

    func testSafeReadOnlyDetection() {
        XCTAssertTrue(BuiltinShellService.isSafeReadOnly("ls -la"))
        XCTAssertFalse(BuiltinShellService.isSafeReadOnly("ls; rm x"))
        XCTAssertFalse(BuiltinShellService.isSafeReadOnly("cat a > b"))
        XCTAssertFalse(BuiltinShellService.isSafeReadOnly("rm x"))
    }

    func testSearchMoveInfo() throws {
        try "needle here".write(to: dir.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
        let s = AllowedDirectoriesFileSystemService.searchFiles(root: dir.path, name: nil, contains: "needle", config: cfg)
        XCTAssertEqual(s["count"] as? Int, 1)
        let m = AllowedDirectoriesFileSystemService.moveFile(from: dir.appendingPathComponent("a.txt").path, to: dir.appendingPathComponent("sub/b.txt").path, config: cfg)
        XCTAssertEqual(m["ok"] as? Bool, true)
        XCTAssertEqual(AllowedDirectoriesFileSystemService.fileInfo(path: dir.appendingPathComponent("sub/b.txt").path, config: cfg)["ok"] as? Bool, true)
        XCTAssertEqual(AllowedDirectoriesFileSystemService.moveFile(from: dir.path, to: "/tmp/x", config: cfg)["ok"] as? Bool, false)
    }
}

final class ToolCatalogExposureTests: XCTestCase {
    func testChatDiscoveryExposesAllFirstPartyToolGroups() {
        let names = Set(GrizzyClawAirFirstPartyToolCatalog.iPadChatDiscovery().servers["grizzyclaw"]?.map(\.name) ?? [])
        for n in SelfManagementToolDescriptors.toolNames + GoogleToolDescriptors.toolNames + ["shell_exec", "search_files", "move_file", "file_info"] {
            XCTAssertTrue(names.contains(n), "\(n) missing from chat discovery")
        }
    }
}
