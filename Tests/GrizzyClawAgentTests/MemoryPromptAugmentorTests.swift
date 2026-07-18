import SQLite3
import XCTest
@testable import GrizzyClawAgent
@testable import GrizzyClawCore

final class MemoryPromptAugmentorTests: XCTestCase {
    private var tempDir: URL!
    private var dbURL: URL!

    override func setUp() async throws {
        try await super.setUp()
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        dbURL = tempDir.appendingPathComponent("workspace_test.db")
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open_v2(dbURL.path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil), SQLITE_OK)
        sqlite3_close(db)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: tempDir)
        try await super.tearDown()
    }

    func testSuffixIncludesIdentityAndQueryHits() throws {
        let userId = SessionPersistence.defaultUserId
        try HybridMemoryStore.storeFact(
            MemoryFact(userId: userId, content: "Prefers dark mode", layer: .identity, category: "preferences"),
            dbURL: dbURL
        )
        try HybridMemoryStore.storeFact(
            MemoryFact(userId: userId, content: "Working on SwiftUI canvas rendering", layer: .episode),
            dbURL: dbURL
        )

        let ws = try decodeWorkspace(id: "test", memoryFile: dbURL.path)
        let suffix = MemoryPromptAugmentor.suffix(userId: userId, workspace: ws, query: "SwiftUI")
        XCTAssertTrue(suffix.contains("## Persistent memory"))
        XCTAssertTrue(suffix.contains("Prefers dark mode"))
        XCTAssertTrue(suffix.contains("SwiftUI canvas"))
    }

    func testSuffixEmptyWhenNoDatabase() throws {
        let ws = try decodeWorkspace(id: "missing", memoryFile: "/tmp/grizzyclaw-missing-\(UUID().uuidString).db")
        let suffix = MemoryPromptAugmentor.suffix(workspace: ws, query: "hello")
        XCTAssertEqual(suffix, "")
    }

    private func decodeWorkspace(id: String, memoryFile: String) throws -> WorkspaceRecord {
        let payload: [String: Any] = [
            "id": id,
            "name": "Test",
            "config": ["memory_file": memoryFile],
        ]
        let data = try JSONSerialization.data(withJSONObject: payload)
        return try JSONDecoder().decode(WorkspaceRecord.self, from: data)
    }
}
