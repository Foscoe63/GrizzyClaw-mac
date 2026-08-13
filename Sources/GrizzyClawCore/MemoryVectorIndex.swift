import Foundation
import SQLite3

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// Dedicated NSW (navigable small world) graph over `memory_embeddings` — local vec DB, not a full table scan.
public enum MemoryVectorIndex {
    public struct Hit: Sendable, Equatable {
        public let factId: String
        public let score: Double
    }

    private static let bruteForceLimit = 48
    private static let defaultNeighbors = 16

    private static let graphSQL = """
        CREATE TABLE IF NOT EXISTS vec_nsw_edges (
            node_id TEXT NOT NULL,
            neighbor_id TEXT NOT NULL,
            PRIMARY KEY (node_id, neighbor_id)
        );
        CREATE INDEX IF NOT EXISTS vec_nsw_edges_neighbor ON vec_nsw_edges(neighbor_id);
        """

    public static func upsert(
        factId: String,
        model: String,
        vector: [Float],
        dbURL: URL,
        maxNeighbors: Int = 16
    ) throws {
        try MemoryEmbeddingStore.upsert(factId: factId, model: model, vector: vector, dbURL: dbURL)
        try connect(factId: factId, vector: vector, dbURL: dbURL, maxNeighbors: max(2, maxNeighbors))
    }

    /// Graph ANN when the index is large; exact cosine for small stores.
    public static func search(
        query: [Float],
        dbURL: URL,
        limit: Int,
        minScore: Double = 0.35,
        ef: Int = 32
    ) throws -> [Hit] {
        guard !query.isEmpty, FileManager.default.fileExists(atPath: dbURL.path) else { return [] }
        let count = try nodeCount(dbURL: dbURL)
        if count <= bruteForceLimit {
            return try MemoryEmbeddingStore.search(query: query, dbURL: dbURL, limit: limit, minScore: minScore)
                .map { Hit(factId: $0.factId, score: $0.score) }
        }
        let seeds = try randomNodeIDs(dbURL: dbURL, count: 3)
        guard !seeds.isEmpty else {
            return try MemoryEmbeddingStore.search(query: query, dbURL: dbURL, limit: limit, minScore: minScore)
                .map { Hit(factId: $0.factId, score: $0.score) }
        }
        var visited = Set<String>()
        var beam: [(String, Double)] = []
        for seed in seeds {
            if let vec = try loadVector(factId: seed, dbURL: dbURL), vec.count == query.count {
                let score = MemoryEmbeddingStore.cosine(query, vec)
                beam.append((seed, score))
                visited.insert(seed)
            }
        }
        var frontier = beam.map(\.0)
        let beamWidth = max(ef, limit * 2)
        while !frontier.isEmpty {
            let current = frontier.removeFirst()
            for neighbor in try neighbors(of: current, dbURL: dbURL) where !visited.contains(neighbor) {
                visited.insert(neighbor)
                guard let vec = try loadVector(factId: neighbor, dbURL: dbURL), vec.count == query.count else { continue }
                let score = MemoryEmbeddingStore.cosine(query, vec)
                beam.append((neighbor, score))
                if score >= minScore {
                    frontier.append(neighbor)
                }
            }
            if beam.count > beamWidth * 4 {
                beam.sort { $0.1 > $1.1 }
                beam = Array(beam.prefix(beamWidth))
                frontier = Array(Set(frontier).intersection(Set(beam.map(\.0))))
            }
        }
        return Array(
            beam
                .filter { $0.1 >= minScore }
                .sorted { $0.1 > $1.1 }
                .prefix(max(1, limit))
                .map { Hit(factId: $0.0, score: $0.1) }
        )
    }

    private static func connect(factId: String, vector: [Float], dbURL: URL, maxNeighbors: Int) throws {
        var db: OpaquePointer?
        guard sqlite3_open_v2(dbURL.path, &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK, let db else { return }
        defer { sqlite3_close(db) }
        sqlite3_exec(db, graphSQL, nil, nil, nil)
        let existing = try MemoryEmbeddingStore.search(query: vector, dbURL: dbURL, limit: maxNeighbors + 1, minScore: -1)
            .map(\.factId)
            .filter { $0 != factId }
            .prefix(maxNeighbors)
        for neighbor in existing {
            insertEdge(db: db, a: factId, b: neighbor)
            insertEdge(db: db, a: neighbor, b: factId)
        }
    }

    private static func insertEdge(db: OpaquePointer, a: String, b: String) {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(
            db,
            "INSERT OR IGNORE INTO vec_nsw_edges(node_id, neighbor_id) VALUES (?, ?)",
            -1,
            &stmt,
            nil
        ) == SQLITE_OK, let stmt else { return }
        defer { sqlite3_finalize(stmt) }
        _ = a.withCString { sqlite3_bind_text(stmt, 1, $0, -1, SQLITE_TRANSIENT) }
        _ = b.withCString { sqlite3_bind_text(stmt, 2, $0, -1, SQLITE_TRANSIENT) }
        _ = sqlite3_step(stmt)
    }

    private static func neighbors(of id: String, dbURL: URL) throws -> [String] {
        var db: OpaquePointer?
        guard sqlite3_open_v2(dbURL.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let db else { return [] }
        defer { sqlite3_close(db) }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(
            db,
            "SELECT neighbor_id FROM vec_nsw_edges WHERE node_id = ?",
            -1,
            &stmt,
            nil
        ) == SQLITE_OK, let stmt else { return [] }
        defer { sqlite3_finalize(stmt) }
        _ = id.withCString { sqlite3_bind_text(stmt, 1, $0, -1, SQLITE_TRANSIENT) }
        var out: [String] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let raw = sqlite3_column_text(stmt, 0) {
                out.append(String(cString: raw))
            }
        }
        return out
    }

    private static func loadVector(factId: String, dbURL: URL) throws -> [Float]? {
        var db: OpaquePointer?
        guard sqlite3_open_v2(dbURL.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let db else { return nil }
        defer { sqlite3_close(db) }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(
            db,
            "SELECT embedding FROM memory_embeddings WHERE fact_id = ?",
            -1,
            &stmt,
            nil
        ) == SQLITE_OK, let stmt else { return nil }
        defer { sqlite3_finalize(stmt) }
        _ = factId.withCString { sqlite3_bind_text(stmt, 1, $0, -1, SQLITE_TRANSIENT) }
        guard sqlite3_step(stmt) == SQLITE_ROW, let blobPtr = sqlite3_column_blob(stmt, 0) else { return nil }
        let nbytes = Int(sqlite3_column_bytes(stmt, 0))
        return MemoryEmbeddingStore.unpack(Data(bytes: blobPtr, count: nbytes))
    }

    private static func nodeCount(dbURL: URL) throws -> Int {
        var db: OpaquePointer?
        guard sqlite3_open_v2(dbURL.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let db else { return 0 }
        defer { sqlite3_close(db) }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT COUNT(*) FROM memory_embeddings", -1, &stmt, nil) == SQLITE_OK, let stmt else {
            return 0
        }
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW else { return 0 }
        return Int(sqlite3_column_int64(stmt, 0))
    }

    private static func randomNodeIDs(dbURL: URL, count: Int) throws -> [String] {
        var db: OpaquePointer?
        guard sqlite3_open_v2(dbURL.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let db else { return [] }
        defer { sqlite3_close(db) }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(
            db,
            "SELECT fact_id FROM memory_embeddings ORDER BY RANDOM() LIMIT ?",
            -1,
            &stmt,
            nil
        ) == SQLITE_OK, let stmt else { return [] }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int(stmt, 1, Int32(max(1, count)))
        var ids: [String] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let raw = sqlite3_column_text(stmt, 0) {
                ids.append(String(cString: raw))
            }
        }
        return ids
    }
}
