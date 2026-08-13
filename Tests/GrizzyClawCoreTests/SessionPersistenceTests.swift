import XCTest
import GrizzyClawCore

final class SessionPersistenceTests: XCTestCase {
    func testRoundTripsImagePathsOnUserTurn() throws {
        let ws = "test_ws_\(UUID().uuidString.prefix(8))"
        let user = "test_user_\(UUID().uuidString.prefix(8))"
        defer { try? SessionPersistence.clearFile(workspaceId: ws, userId: user) }

        let turns = [
            PersistedChatTurn(role: "user", content: "see this", imagePaths: ["/tmp/a.png", "/tmp/b.jpg"]),
            PersistedChatTurn(role: "assistant", content: "I see two images."),
        ]
        try SessionPersistence.saveTurns(turns, workspaceId: ws, userId: user)

        let loaded = try SessionPersistence.loadTurns(workspaceId: ws, userId: user)
        XCTAssertEqual(loaded.count, 2)
        XCTAssertEqual(loaded[0].imagePaths, ["/tmp/a.png", "/tmp/b.jpg"])
        XCTAssertNil(loaded[1].imagePaths)
    }

    func testLegacySessionWithoutImagePathsStillLoads() throws {
        let ws = "legacy_ws_\(UUID().uuidString.prefix(8))"
        defer { try? SessionPersistence.clearFile(workspaceId: ws) }

        let url = SessionPersistence.sessionFileURL(workspaceId: ws)
        try GrizzyClawPaths.ensureSessionsDirectoryExists()
        let json = """
        [{"role":"user","content":"hello"}]
        """.data(using: .utf8)!
        try json.write(to: url)

        let loaded = try SessionPersistence.loadTurns(workspaceId: ws)
        XCTAssertEqual(loaded.count, 1)
        XCTAssertEqual(loaded[0].content, "hello")
        XCTAssertNil(loaded[0].imagePaths)
    }
}

final class ExecSafeCommandsConfigTests: XCTestCase {
    func testParsesExecSafeCommandsSkipApproval() {
        let snap = UserConfigSnapshot(
            parsing: ["exec_safe_commands_skip_approval": false],
            configPath: URL(fileURLWithPath: "/tmp/grizzy-test-config.yaml")
        )
        XCTAssertFalse(snap.execSafeCommandsSkipApproval)
    }

    func testDefaultsExecSafeCommandsSkipApprovalTrue() {
        let snap = UserConfigSnapshot(
            parsing: [:],
            configPath: URL(fileURLWithPath: "/tmp/grizzy-test-config.yaml")
        )
        XCTAssertTrue(snap.execSafeCommandsSkipApproval)
    }
}
