import XCTest
@testable import GrizzyClawCore
import SQLite3

final class MemoryDedupeTests: XCTestCase {
    func testJaccardIdentical() {
        XCTAssertEqual(MemoryDedupe.jaccard("SwiftUI dark mode", "SwiftUI dark mode"), 1, accuracy: 0.001)
    }

    func testJaccardRelated() {
        let sim = MemoryDedupe.jaccard("User prefers dark mode in SwiftUI", "Prefers dark mode for SwiftUI apps")
        XCTAssertGreaterThan(sim, 0.4)
    }

    func testClustersAndMerge() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let dbURL = dir.appendingPathComponent("mem.db")
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open_v2(dbURL.path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil), SQLITE_OK)
        sqlite3_close(db)

        let user = SessionPersistence.defaultUserId
        let a = MemoryFact(userId: user, content: "Prefers dark mode SwiftUI", layer: .episode)
        let b = MemoryFact(userId: user, content: "Prefers dark mode SwiftUI apps", layer: .episode)
        let c = MemoryFact(userId: user, content: "Likes hiking on weekends", layer: .episode)
        try HybridMemoryStore.storeFact(a, dbURL: dbURL)
        try HybridMemoryStore.storeFact(b, dbURL: dbURL)
        try HybridMemoryStore.storeFact(c, dbURL: dbURL)

        let clusters = MemoryDedupe.clusters(from: try HybridMemoryStore.listFacts(userId: user, dbURL: dbURL), threshold: 0.4)
        XCTAssertEqual(clusters.count, 1)
        try MemoryDedupe.merge(cluster: clusters[0], dbURL: dbURL)
        let remaining = try HybridMemoryStore.listFacts(userId: user, dbURL: dbURL)
        XCTAssertEqual(remaining.count, 2)
    }

    func testPinAndDeleteFact() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let dbURL = dir.appendingPathComponent("mem.db")
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open_v2(dbURL.path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil), SQLITE_OK)
        sqlite3_close(db)

        let user = SessionPersistence.defaultUserId
        let fact = MemoryFact(userId: user, content: "Pin me", layer: .episode)
        try HybridMemoryStore.storeFact(fact, dbURL: dbURL)
        XCTAssertTrue(try HybridMemoryStore.pinFact(id: fact.id, dbURL: dbURL, pinned: true))
        XCTAssertEqual(try HybridMemoryStore.facts(ids: [fact.id], dbURL: dbURL).first?.layer, .pinned)
        XCTAssertTrue(try HybridMemoryStore.deleteFact(id: fact.id, dbURL: dbURL))
        XCTAssertTrue(try HybridMemoryStore.facts(ids: [fact.id], dbURL: dbURL).isEmpty)
    }
}

final class CrossWorkspaceMemoryIndexTests: XCTestCase {
    func testBrowseFiltersQuery() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let dbURL = dir.appendingPathComponent("ws.db")
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open_v2(dbURL.path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil), SQLITE_OK)
        sqlite3_close(db)

        let user = SessionPersistence.defaultUserId
        try HybridMemoryStore.storeFact(MemoryFact(userId: user, content: "Alpha project deadline", layer: .episode), dbURL: dbURL)
        try HybridMemoryStore.storeFact(MemoryFact(userId: user, content: "Beta unrelated note", layer: .episode), dbURL: dbURL)

        let hits = try CrossWorkspaceMemoryIndex.browse(
            workspaces: [("ws1", "One", dbURL)],
            userId: user,
            query: "deadline"
        )
        XCTAssertEqual(hits.count, 1)
        XCTAssertEqual(hits.first?.workspaceName, "One")
    }
}
