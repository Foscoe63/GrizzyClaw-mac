import SQLite3
import XCTest
@testable import GrizzyClawCore

final class HybridMemoryStoreTests: XCTestCase {
    private var tempDir: URL!
    private var dbURL: URL!

    override func setUp() async throws {
        try await super.setUp()
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        dbURL = tempDir.appendingPathComponent("test_memory.db")
        // HybridMemoryStore.storeFact requires an existing SQLite file.
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open_v2(dbURL.path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil), SQLITE_OK)
        sqlite3_close(db)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: tempDir)
        try await super.tearDown()
    }

    func testStoreAndListFacts() throws {
        let userId = SessionPersistence.defaultUserId
        let fact = MemoryFact(userId: userId, content: "Prefers dark mode", layer: .identity, category: "preferences")
        try HybridMemoryStore.storeFact(fact, dbURL: dbURL)

        let results = try HybridMemoryStore.listFacts(userId: userId, dbURL: dbURL)
        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(results.first?.content, "Prefers dark mode")
        XCTAssertEqual(results.first?.layer, .identity)
    }

    func testStoreFactCreatesDatabaseIfMissing() throws {
        let missing = tempDir.appendingPathComponent("created_on_write.db")
        XCTAssertFalse(FileManager.default.fileExists(atPath: missing.path))
        try HybridMemoryStore.storeFact(
            MemoryFact(userId: SessionPersistence.defaultUserId, content: "Created on write", layer: .pinned),
            dbURL: missing
        )
        XCTAssertTrue(FileManager.default.fileExists(atPath: missing.path))
        let listed = try HybridMemoryStore.listFacts(userId: SessionPersistence.defaultUserId, dbURL: missing)
        XCTAssertEqual(listed.count, 1)
    }

    func testEmptySearchListsRecentFacts() throws {
        let userId = SessionPersistence.defaultUserId
        try HybridMemoryStore.storeFact(
            MemoryFact(userId: userId, content: "Listed without a query", layer: .episode),
            dbURL: dbURL
        )
        let results = try HybridMemoryStore.search(userId: userId, query: "", dbURL: dbURL)
        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(results.first?.fact.content, "Listed without a query")
    }

    func testSummaryCounts() throws {
        let userId = SessionPersistence.defaultUserId
        try HybridMemoryStore.storeFact(MemoryFact(userId: userId, content: "Identity fact", layer: .identity), dbURL: dbURL)
        try HybridMemoryStore.storeFact(MemoryFact(userId: userId, content: "Pinned fact", layer: .pinned), dbURL: dbURL)
        try HybridMemoryStore.storeFact(MemoryFact(userId: userId, content: "Episode fact", layer: .episode), dbURL: dbURL)

        let summary = try HybridMemoryStore.summary(userId: userId, dbURL: dbURL)
        XCTAssertEqual(summary.totalFacts, 3)
        XCTAssertEqual(summary.byLayer[.identity], 1)
        XCTAssertEqual(summary.byLayer[.pinned], 1)
        XCTAssertEqual(summary.byLayer[.episode], 1)
    }

    func testSearchReturnsRelevantResults() throws {
        let userId = SessionPersistence.defaultUserId
        try HybridMemoryStore.storeFact(
            MemoryFact(userId: userId, content: "User likes SwiftUI development", layer: .episode),
            dbURL: dbURL
        )
        try HybridMemoryStore.storeFact(
            MemoryFact(userId: userId, content: "User dislikes manual testing", layer: .pinned),
            dbURL: dbURL
        )

        let results = try HybridMemoryStore.search(userId: userId, query: "SwiftUI", dbURL: dbURL)
        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(results.first?.fact.content, "User likes SwiftUI development")
    }

    func testSalienceScorer() {
        let low = MemorySalienceScorer.score(content: "hi", context: nil, layer: .episode)
        let high = MemorySalienceScorer.score(
            content: "Remember this important detail always",
            context: "work",
            layer: .identity
        )
        XCTAssertLessThan(low, high)
    }

    func testCompactorSkipsFresh() throws {
        let userId = SessionPersistence.defaultUserId
        try HybridMemoryStore.storeFact(
            MemoryFact(userId: userId, content: "Recent fact", layer: .episode, salienceScore: 0.1),
            dbURL: dbURL
        )
        let removed = try MemoryCompactor.compact(userId: userId, dbURL: dbURL)
        XCTAssertEqual(removed, 0)
    }
}
