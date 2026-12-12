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

    func testSuffixIncludesIdentityAndQueryHits() async throws {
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
        let suffix = await MemoryPromptAugmentor.suffix(userId: userId, workspace: ws, query: "SwiftUI")
        XCTAssertTrue(suffix.contains("## Persistent memory"))
        XCTAssertTrue(suffix.contains("Prefers dark mode"))
        XCTAssertTrue(suffix.contains("SwiftUI canvas"))
    }

    func testSuffixEmptyWhenNoDatabase() async throws {
        let ws = try decodeWorkspace(id: "missing", memoryFile: "/tmp/grizzyclaw-missing-\(UUID().uuidString).db")
        let suffix = await MemoryPromptAugmentor.suffix(workspace: ws, query: "hello")
        XCTAssertEqual(suffix, "")
    }

    func testSuffixIncludesLegacyMemoryItemsAndHonorsLimit() async throws {
        let userId = SessionPersistence.defaultUserId
        try createLegacyMemoryTable()
        try WorkspaceMemorySQLite.addMemory(
            id: UUID().uuidString,
            userId: userId,
            content: "Likes espresso over drip coffee",
            category: "preferences",
            dbURL: dbURL
        )
        try WorkspaceMemorySQLite.addMemory(
            id: UUID().uuidString,
            userId: userId,
            content: "Working on espresso machine firmware",
            category: "projects",
            dbURL: dbURL
        )

        let ws = try decodeWorkspace(id: "legacy", memoryFile: dbURL.path)
        let suffix = await MemoryPromptAugmentor.suffix(userId: userId, workspace: ws, query: "espresso", maxFacts: 1)
        XCTAssertTrue(suffix.contains("## Persistent memory"))
        XCTAssertTrue(suffix.contains("espresso"))
        let factLines = suffix.split(separator: "\n").filter { $0.hasPrefix("- [") }
        XCTAssertEqual(factLines.count, 1)
    }

    private func createLegacyMemoryTable() throws {
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open_v2(dbURL.path, &db, SQLITE_OPEN_READWRITE, nil), SQLITE_OK)
        defer { sqlite3_close(db) }
        let sql = """
            CREATE TABLE IF NOT EXISTS memory_items (
                id TEXT PRIMARY KEY,
                user_id TEXT,
                content TEXT,
                category TEXT,
                created_at TEXT
            );
            """
        XCTAssertEqual(sqlite3_exec(db, sql, nil, nil, nil), SQLITE_OK)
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
