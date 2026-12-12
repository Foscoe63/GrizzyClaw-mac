import SQLite3
import XCTest
@testable import GrizzyClawCore

final class MemoryEmbeddingStoreTests: XCTestCase {
    private var tempDir: URL!
    private var dbURL: URL!

    override func setUp() async throws {
        try await super.setUp()
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        dbURL = tempDir.appendingPathComponent("embed.db")
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open_v2(dbURL.path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil), SQLITE_OK)
        sqlite3_close(db)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: tempDir)
        try await super.tearDown()
    }

    func testCosineIdenticalIsOne() {
        let v: [Float] = [1, 0, 0]
        XCTAssertEqual(MemoryEmbeddingStore.cosine(v, v), 1, accuracy: 0.0001)
    }

    func testSearchRanksNearestVector() throws {
        let a: [Float] = [1, 0, 0]
        let b: [Float] = [0.9, 0.1, 0]
        let c: [Float] = [0, 1, 0]
        try MemoryEmbeddingStore.upsert(factId: "a", model: "test", vector: a, dbURL: dbURL)
        try MemoryEmbeddingStore.upsert(factId: "b", model: "test", vector: b, dbURL: dbURL)
        try MemoryEmbeddingStore.upsert(factId: "c", model: "test", vector: c, dbURL: dbURL)

        let hits = try MemoryEmbeddingStore.search(query: [1, 0, 0], dbURL: dbURL, limit: 2, minScore: 0.5)
        XCTAssertEqual(hits.map(\.factId), ["a", "b"])
        XCTAssertGreaterThan(hits[0].score, hits[1].score)
    }

    func testMissingFactIDs() throws {
        try MemoryEmbeddingStore.upsert(factId: "kept", model: "test", vector: [1, 0], dbURL: dbURL)
        let missing = try MemoryEmbeddingStore.missingFactIDs(among: ["kept", "gone"], dbURL: dbURL)
        XCTAssertEqual(missing, ["gone"])
    }

    func testPackRoundTrip() {
        let v: [Float] = [0.25, -1.5, 3]
        XCTAssertEqual(MemoryEmbeddingStore.unpack(MemoryEmbeddingStore.pack(v)), v)
    }
}
