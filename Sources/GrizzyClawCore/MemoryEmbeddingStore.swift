import Foundation
import SQLite3

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// Local float32 embedding index for hybrid memory facts (`memory_embeddings`).
/// Used when an embedding model is configured; LIKE search remains the fallback.
public enum MemoryEmbeddingStore {
    public struct Hit: Sendable, Equatable {
        public let factId: String
        public let score: Double
    }

    private static let tableSQL = """
        CREATE TABLE IF NOT EXISTS memory_embeddings (
            fact_id TEXT PRIMARY KEY,
            model TEXT NOT NULL,
            dim INTEGER NOT NULL,
            embedding BLOB NOT NULL,
            updated_at TEXT NOT NULL
        );
        """

    public static func upsert(factId: String, model: String, vector: [Float], dbURL: URL) throws {
        guard !vector.isEmpty, FileManager.default.fileExists(atPath: dbURL.path) else { return }
        var db: OpaquePointer?
        guard sqlite3_open_v2(dbURL.path, &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK, let db else { return }
        defer { sqlite3_close(db) }
        sqlite3_exec(db, tableSQL, nil, nil, nil)
        var stmt: OpaquePointer?
        let sql = """
            INSERT INTO memory_embeddings (fact_id, model, dim, embedding, updated_at)
            VALUES (?, ?, ?, ?, ?)
            ON CONFLICT(fact_id) DO UPDATE SET
                model = excluded.model,
                dim = excluded.dim,
                embedding = excluded.embedding,
                updated_at = excluded.updated_at
            """
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return }
        defer { sqlite3_finalize(stmt) }
        _ = factId.withCString { sqlite3_bind_text(stmt, 1, $0, -1, SQLITE_TRANSIENT) }
        _ = model.withCString { sqlite3_bind_text(stmt, 2, $0, -1, SQLITE_TRANSIENT) }
        sqlite3_bind_int(stmt, 3, Int32(vector.count))
        let blob = pack(vector)
        _ = blob.withUnsafeBytes { ptr in
            sqlite3_bind_blob(stmt, 4, ptr.baseAddress, Int32(blob.count), SQLITE_TRANSIENT)
        }
        let now = ISO8601DateFormatter().string(from: Date())
        _ = now.withCString { sqlite3_bind_text(stmt, 5, $0, -1, SQLITE_TRANSIENT) }
        _ = sqlite3_step(stmt)
    }

    public static func missingFactIDs(among ids: [String], dbURL: URL) throws -> [String] {
        guard !ids.isEmpty, FileManager.default.fileExists(atPath: dbURL.path) else { return ids }
        var db: OpaquePointer?
        guard sqlite3_open_v2(dbURL.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let db else { return ids }
        defer { sqlite3_close(db) }
        var present = Set<String>()
        let placeholders = Array(repeating: "?", count: ids.count).joined(separator: ",")
        let sql = "SELECT fact_id FROM memory_embeddings WHERE fact_id IN (\(placeholders))"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return ids }
        defer { sqlite3_finalize(stmt) }
        for (i, id) in ids.enumerated() {
            _ = id.withCString { sqlite3_bind_text(stmt, Int32(i + 1), $0, -1, SQLITE_TRANSIENT) }
        }
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let raw = sqlite3_column_text(stmt, 0) {
                present.insert(String(cString: raw))
            }
        }
        return ids.filter { !present.contains($0) }
    }

    public static func search(query: [Float], dbURL: URL, limit: Int, minScore: Double = 0.35) throws -> [Hit] {
        guard !query.isEmpty, FileManager.default.fileExists(atPath: dbURL.path) else { return [] }
        var db: OpaquePointer?
        guard sqlite3_open_v2(dbURL.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let db else { return [] }
        defer { sqlite3_close(db) }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT fact_id, embedding FROM memory_embeddings", -1, &stmt, nil) == SQLITE_OK, let stmt else {
            return []
        }
        defer { sqlite3_finalize(stmt) }
        var hits: [Hit] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let id = sqlite3_column_text(stmt, 0).map { String(cString: $0) } ?? ""
            guard !id.isEmpty else { continue }
            guard let blobPtr = sqlite3_column_blob(stmt, 1) else { continue }
            let nbytes = Int(sqlite3_column_bytes(stmt, 1))
            let data = Data(bytes: blobPtr, count: nbytes)
            let vector = unpack(data)
            guard vector.count == query.count, !vector.isEmpty else { continue }
            let score = cosine(query, vector)
            if score >= minScore {
                hits.append(Hit(factId: id, score: score))
            }
        }
        return Array(hits.sorted { $0.score > $1.score }.prefix(max(1, limit)))
    }

    public static func cosine(_ a: [Float], _ b: [Float]) -> Double {
        guard a.count == b.count, !a.isEmpty else { return 0 }
        var dot: Float = 0
        var na: Float = 0
        var nb: Float = 0
        for i in a.indices {
            dot += a[i] * b[i]
            na += a[i] * a[i]
            nb += b[i] * b[i]
        }
        let denom = sqrt(Double(na)) * sqrt(Double(nb))
        guard denom > 0 else { return 0 }
        return Double(dot) / denom
    }

    public static func pack(_ vector: [Float]) -> Data {
        return vector.withUnsafeBufferPointer { Data(buffer: $0) }
    }

    public static func unpack(_ data: Data) -> [Float] {
        guard data.count >= MemoryLayout<Float>.size else { return [] }
        let count = data.count / MemoryLayout<Float>.size
        return data.withUnsafeBytes { ptr in
            let base = ptr.bindMemory(to: Float.self)
            return Array(base.prefix(count))
        }
    }
}
