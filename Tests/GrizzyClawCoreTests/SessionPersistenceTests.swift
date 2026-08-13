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

    func testBranchArchivesFullTranscriptAndKeepsPrefix() throws {
        let ws = "branch_ws_\(UUID().uuidString.prefix(8))"
        defer {
            try? SessionPersistence.clearFile(workspaceId: ws)
            let dir = GrizzyClawPaths.sessionsDirectory
            if let items = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
                for u in items where u.lastPathComponent.hasPrefix("\(ws)_") {
                    try? FileManager.default.removeItem(at: u)
                }
            }
        }

        let full = [
            PersistedChatTurn(role: "user", content: "hello"),
            PersistedChatTurn(role: "assistant", content: "hi"),
            PersistedChatTurn(role: "user", content: "again"),
            PersistedChatTurn(role: "assistant", content: "ok"),
        ]
        try SessionPersistence.saveTurns(full, workspaceId: ws)
        let prefix = Array(full.prefix(2))
        let archived = try SessionPersistence.branchFromPrefix(prefix, workspaceId: ws)
        XCTAssertNotNil(archived)
        let loaded = try SessionPersistence.loadTurns(workspaceId: ws)
        XCTAssertEqual(loaded, prefix)
        let archivedTurns = try JSONSerialization.jsonObject(with: Data(contentsOf: archived!)) as? [[String: Any]]
        XCTAssertEqual(archivedTurns?.count, 4)
    }

    func testRoundTripsReasoningAndArtifacts() throws {
        let ws = "art_ws_\(UUID().uuidString.prefix(8))"
        defer { try? SessionPersistence.clearFile(workspaceId: ws) }

        let turns = [
            PersistedChatTurn(
                role: "assistant",
                content: "done",
                reasoning: "step by step",
                artifacts: [
                    PersistedChatArtifact(kind: "html", title: "Page", language: "html", content: "<p>Hi</p>"),
                ]
            ),
        ]
        try SessionPersistence.saveTurns(turns, workspaceId: ws)
        let loaded = try SessionPersistence.loadTurns(workspaceId: ws)
        XCTAssertEqual(loaded.count, 1)
        XCTAssertEqual(loaded[0].reasoning, "step by step")
        XCTAssertEqual(loaded[0].artifacts?.first?.kind, "html")
        XCTAssertEqual(loaded[0].artifacts?.first?.content, "<p>Hi</p>")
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

    func testParsesMemoryRetrievalLimit() {
        let snap = UserConfigSnapshot(
            parsing: ["memory_retrieval_limit": 3],
            configPath: URL(fileURLWithPath: "/tmp/grizzy-test-config.yaml")
        )
        XCTAssertEqual(snap.memoryRetrievalLimit, 3)
    }

    func testParsesEmbeddingSettings() {
        let snap = UserConfigSnapshot(
            parsing: [
                "embedding_provider": "ollama",
                "embedding_model": "nomic-embed-text",
                "embedding_url": "http://127.0.0.1:11434",
            ],
            configPath: URL(fileURLWithPath: "/tmp/grizzy-test-config.yaml")
        )
        XCTAssertEqual(snap.embeddingProvider, "ollama")
        XCTAssertEqual(snap.embeddingModel, "nomic-embed-text")
        XCTAssertEqual(snap.embeddingUrl, "http://127.0.0.1:11434")
    }

    func testDefaultsExecSafeCommandsSkipApprovalTrue() {
        let snap = UserConfigSnapshot(
            parsing: [:],
            configPath: URL(fileURLWithPath: "/tmp/grizzy-test-config.yaml")
        )
        XCTAssertTrue(snap.execSafeCommandsSkipApproval)
    }
}
