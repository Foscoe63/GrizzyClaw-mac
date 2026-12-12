import XCTest
@testable import GrizzyClawAgent
@testable import GrizzyClawCore

final class SelfManagementToolsTests: XCTestCase {
    private var home: URL!
    private var cfg: UserConfigSnapshot!

    override func setUp() {
        super.setUp()
        home = FileManager.default.temporaryDirectory.appendingPathComponent("sm-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        GrizzyClawPaths.homeOverride = home
        GrizzyClawPaths.resetHomeCacheForTests()
        var c = UserConfigSnapshot.empty
        c.mcpServersFile = home.appendingPathComponent("mcp.json").path
        c.allowedDirectories = [home.path]
        cfg = c
    }

    override func tearDown() {
        GrizzyClawPaths.homeOverride = nil
        GrizzyClawPaths.resetHomeCacheForTests()
        try? FileManager.default.removeItem(at: home)
        super.tearDown()
    }

    private func call(_ tool: String, _ args: [String: Any]) -> [String: Any] {
        let s = GrizzyClawSelfManagementTools.handle(tool: tool, arguments: args, config: cfg)
        return (try? JSONSerialization.jsonObject(with: Data(s.utf8)) as? [String: Any]) ?? [:]
    }

    func testMCPServerLifecycleAndMasking() {
        XCTAssertEqual(call("add_mcp_server", ["name": "x", "command": "npx", "args": ["-y", "p"], "env": ["K": "secret"]])["ok"] as? Bool, true)
        XCTAssertEqual(call("add_mcp_server", ["name": "x", "url": "https://a"])["ok"] as? Bool, false)
        let listed = call("list_mcp_servers", [:])
        let text = String(describing: listed)
        XCTAssertFalse(text.contains("secret"))
        XCTAssertEqual(call("set_mcp_server_enabled", ["name": "x", "enabled": false])["ok"] as? Bool, true)
        XCTAssertEqual(call("remove_mcp_server", ["name": "x"])["ok"] as? Bool, true)
        XCTAssertEqual(call("remove_mcp_server", ["name": "x"])["ok"] as? Bool, false)
    }

    func testWatcherRespectsAllowedDirectories() {
        XCTAssertEqual(call("create_watcher", ["name": "w", "instructions": "i", "watch_path": "/etc"])["ok"] as? Bool, false)
        let ok = call("create_watcher", ["name": "w", "instructions": "i", "watch_path": home.path])
        XCTAssertEqual(ok["ok"] as? Bool, true)
        let id = (ok["result"] as? [String: Any])?["watcher_id"] as? String ?? ""
        XCTAssertEqual(call("update_watcher", ["watcher_id": id, "enabled": false])["ok"] as? Bool, true)
        XCTAssertEqual(call("delete_watcher", ["watcher_id": id])["ok"] as? Bool, true)
    }

    func testWorkspaceCreateAndUpdate() {
        let r = call("create_workspace", ["name": "Ops", "llm_model": "m1"])
        let id = (r["result"] as? [String: Any])?["workspace_id"] as? String ?? ""
        XCTAssertFalse(id.isEmpty)
        XCTAssertEqual(call("update_workspace", ["workspace_id": id, "llm_model": "m2", "temperature": 0.2])["ok"] as? Bool, true)
        XCTAssertTrue(String(describing: call("list_workspaces", [:])).contains("m2"))
    }

    func testApprovalGating() {
        XCTAssertTrue(ToolApprovalPolicy.requiresApproval(server: "grizzyclaw", tool: "add_mcp_server", arguments: [:], skipSafeCommands: false, alwaysAllowedPairs: []))
        XCTAssertFalse(ToolApprovalPolicy.requiresApproval(server: "grizzyclaw", tool: "list_watchers", arguments: [:], skipSafeCommands: false, alwaysAllowedPairs: []))
    }
}
