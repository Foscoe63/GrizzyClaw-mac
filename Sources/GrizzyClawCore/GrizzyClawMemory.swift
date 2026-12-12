import Foundation
import SQLite3

// MARK: - Memory Enums

public enum MemoryLayer: String, Codable, Sendable, CaseIterable {
    case identity = "identity"
    case pinned = "pinned"
    case episode = "episode"

    public var displayName: String {
        switch self {
        case .identity: return "Identity"
        case .pinned: return "Pinned"
        case .episode: return "Episode"
        }
    }

    public var priority: Int {
        switch self {
        case .identity: return 3
        case .pinned: return 2
        case .episode: return 1
        }
    }
}

public struct MemoryScope: Sendable, Equatable {
    public let workspaceId: String?
    public let channelName: String?
    public let userId: String

    public init(workspaceId: String? = nil, channelName: String? = nil, userId: String? = nil) {
        self.workspaceId = workspaceId
        self.channelName = channelName
        self.userId = userId ?? SessionPersistence.defaultUserId
    }

    public var isShared: Bool {
        channelName != nil || workspaceId == nil
    }
}

public struct MemoryFact: Identifiable, Codable, Sendable, Hashable {
    public let id: String
    public let userId: String
    public let content: String
    public let context: String?
    public let layer: MemoryLayer
    public let category: String
    public let workspaceId: String?
    public let tags: [String]
    public let salienceScore: Double
    public let sourceSessionId: String?
    public let sourceMessageId: String?
    public let pinnedAt: Date?
    public let identityKey: String?
    public let expiresAt: Date?
    public let lastAccessedAt: Date
    public let accessCount: Int
    public let createdAt: Date
    public let updatedAt: Date

    public init(
        id: String = UUID().uuidString,
        userId: String = SessionPersistence.defaultUserId,
        content: String,
        context: String? = nil,
        layer: MemoryLayer = .episode,
        category: String = "general",
        workspaceId: String? = nil,
        tags: [String] = [],
        salienceScore: Double = 0.5,
        sourceSessionId: String? = nil,
        sourceMessageId: String? = nil,
        pinnedAt: Date? = nil,
        identityKey: String? = nil,
        expiresAt: Date? = nil,
        lastAccessedAt: Date = Date(),
        accessCount: Int = 0,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.userId = userId
        self.content = content
        self.context = context
        self.layer = layer
        self.category = category
        self.workspaceId = workspaceId
        self.tags = tags
        self.salienceScore = salienceScore
        self.sourceSessionId = sourceSessionId
        self.sourceMessageId = sourceMessageId
        self.pinnedAt = pinnedAt
        self.identityKey = identityKey
        self.expiresAt = expiresAt
        self.lastAccessedAt = lastAccessedAt
        self.accessCount = accessCount
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public func updating(
        content: String? = nil,
        category: String? = nil,
        layer: MemoryLayer? = nil,
        pinnedAt: Date?? = nil,
        updatedAt: Date = Date()
    ) -> MemoryFact {
        MemoryFact(
            id: id,
            userId: userId,
            content: content ?? self.content,
            context: context,
            layer: layer ?? self.layer,
            category: category ?? self.category,
            workspaceId: workspaceId,
            tags: tags,
            salienceScore: salienceScore,
            sourceSessionId: sourceSessionId,
            sourceMessageId: sourceMessageId,
            pinnedAt: pinnedAt ?? self.pinnedAt,
            identityKey: identityKey,
            expiresAt: expiresAt,
            lastAccessedAt: lastAccessedAt,
            accessCount: accessCount,
            createdAt: createdAt,
            updatedAt: updatedAt
        )
    }
}

public struct MemorySearchResult: Identifiable, Sendable, Hashable {
    public let id: String
    public let fact: MemoryFact
    public let score: Double
    public let matchReason: String

    public init(id: String = UUID().uuidString, fact: MemoryFact, score: Double, matchReason: String) {
        self.id = id
        self.fact = fact
        self.score = score
        self.matchReason = matchReason
    }
}

public struct MemorySummary: Sendable {
    public let totalFacts: Int
    public let byLayer: [MemoryLayer: Int]
    public let byCategory: [String: Int]
    public let recentFacts: [MemoryFact]
    public let topTags: [String: Int]
    public let pendingCompaction: Int

    public init(
        totalFacts: Int = 0,
        byLayer: [MemoryLayer: Int] = [:],
        byCategory: [String: Int] = [:],
        recentFacts: [MemoryFact] = [],
        topTags: [String: Int] = [:],
        pendingCompaction: Int = 0
    ) {
        self.totalFacts = totalFacts
        self.byLayer = byLayer
        self.byCategory = byCategory
        self.recentFacts = recentFacts
        self.topTags = topTags
        self.pendingCompaction = pendingCompaction
    }
}

// MARK: - Hybrid Memory Store

public enum HybridMemoryStore {
    fileprivate static let tableName = "memory_hybrid"

    public static func storeFact(_ fact: MemoryFact, dbURL: URL) throws {
        try WorkspaceMemoryDatabase.ensureReady(at: dbURL)
        var db: OpaquePointer?
        guard sqlite3_open_v2(dbURL.path, &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK, let db else {
            throw MemorySQLiteError.openFailed
        }
        defer { sqlite3_close(db) }

        _ = try ensureSchema(db: db)

        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, upsertSQL, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw MemorySQLiteError.prepareFailed
        }
        defer { sqlite3_finalize(stmt) }

        bindText(stmt, 1, fact.id)
        bindText(stmt, 2, fact.userId)
        bindText(stmt, 3, fact.content)
        optionalBindText(stmt, 4, fact.context)
        bindText(stmt, 5, fact.layer.rawValue)
        bindText(stmt, 6, fact.category)
        optionalBindText(stmt, 7, fact.workspaceId)
        optionalBindJSON(stmt, 8, fact.tags)
        sqlite3_bind_double(stmt, 9, fact.salienceScore)
        optionalBindText(stmt, 10, fact.sourceSessionId)
        optionalBindText(stmt, 11, fact.sourceMessageId)
        optionalBindText(stmt, 12, fact.pinnedAt.map(iso8601String))
        optionalBindText(stmt, 13, fact.identityKey)
        optionalBindText(stmt, 14, fact.expiresAt.map(iso8601String))
        optionalBindText(stmt, 15, iso8601String(fact.lastAccessedAt))
        sqlite3_bind_int64(stmt, 16, Int64(fact.accessCount))
        optionalBindText(stmt, 17, iso8601String(fact.createdAt))
        optionalBindText(stmt, 18, iso8601String(fact.updatedAt))

        let rc = sqlite3_step(stmt)
        if rc != SQLITE_DONE {
            throw MemorySQLiteError.prepareFailed
        }
        upsertFTS(db: db, fact: fact)
    }

    public static func listFacts(
        userId: String,
        dbURL: URL,
        layer: MemoryLayer? = nil,
        category: String? = nil,
        workspaceId: String? = nil,
        limit: Int = 100,
        offset: Int = 0
    ) throws -> [MemoryFact] {
        guard FileManager.default.fileExists(atPath: dbURL.path) else { return [] }
        var db: OpaquePointer?
        guard sqlite3_open_v2(dbURL.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let db else { return [] }
        defer { sqlite3_close(db) }
        _ = try ensureSchema(db: db)
        var conditions = ["user_id = ?"]
        var args: [Any] = [userId]
        if let layer { conditions.append("layer = ?"); args.append(layer.rawValue) }
        if let category { conditions.append("category = ?"); args.append(category) }
        if let workspaceId { conditions.append("workspace_id = ?"); args.append(workspaceId) }

        let sql = """
            SELECT id, user_id, content, context, layer, category, workspace_id,
                   tags, salience_score, source_session_id, source_message_id, pinned_at,
                   identity_key, expires_at, last_accessed_at, access_count, created_at, updated_at
            FROM \(tableName)
            WHERE \(conditions.joined(separator: " AND "))
            ORDER BY
                CASE WHEN layer = 'identity' THEN 1 WHEN layer = 'pinned' THEN 2 ELSE 3 END,
                salience_score DESC,
                created_at DESC
            LIMIT ? OFFSET ?
            """
        return try query(db: db, sql: sql, args: args + [limit, offset])
    }

    public static func summary(userId: String, dbURL: URL) throws -> MemorySummary {
        guard FileManager.default.fileExists(atPath: dbURL.path) else { return MemorySummary() }
        var db: OpaquePointer?
        guard sqlite3_open_v2(dbURL.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let db else { return MemorySummary() }
        defer { sqlite3_close(db) }
        _ = try ensureSchema(db: db)

        let total = try count(db: db, sql: "SELECT COUNT(*) FROM \(tableName) WHERE user_id = ?", args: [userId])
        var byLayer: [MemoryLayer: Int] = [:]
        for layer in MemoryLayer.allCases {
            byLayer[layer] = try count(db: db, sql: "SELECT COUNT(*) FROM \(tableName) WHERE user_id = ? AND layer = ?", args: [userId, layer.rawValue])
        }

        var byCategory: [String: Int] = [:]
        var catStmt: OpaquePointer?
        if sqlite3_prepare_v2(db, "SELECT COALESCE(category, 'general') AS category, COUNT(*) AS item_count FROM \(tableName) WHERE user_id = ? GROUP BY category ORDER BY item_count DESC", -1, &catStmt, nil) == SQLITE_OK {
            defer { sqlite3_finalize(catStmt) }
            while sqlite3_step(catStmt) == SQLITE_ROW {
                let name = sqlite3_column_text(catStmt, 0).map { String(cString: $0) } ?? "general"
                let count = Int(sqlite3_column_int64(catStmt, 1))
                byCategory[name] = count
            }
        }

        let recent = try listFacts(userId: userId, dbURL: dbURL, limit: 5)
        let pending = try count(db: db, sql: "SELECT COUNT(*) FROM \(tableName) WHERE user_id = ? AND layer = 'episode' AND salience_score < ? AND updated_at < datetime('now', ?)", args: [userId, 0.25, "-7 days"])

        var topTags: [String: Int] = [:]
        var tagStmt: OpaquePointer?
        if sqlite3_prepare_v2(db, "SELECT tags FROM \(tableName) WHERE tags IS NOT NULL AND tags != ''", -1, &tagStmt, nil) == SQLITE_OK {
            defer { sqlite3_finalize(tagStmt) }
            var tagCounts: [String: Int] = [:]
            while sqlite3_step(tagStmt) == SQLITE_ROW {
                guard let raw = sqlite3_column_text(tagStmt, 0) else { continue }
                let json = String(cString: raw)
                guard let data = json.data(using: .utf8),
                      let tags = try? JSONSerialization.jsonObject(with: data) as? [String] else { continue }
                for tag in tags { tagCounts[tag, default: 0] += 1 }
            }
            topTags = Dictionary(uniqueKeysWithValues: Array(tagCounts.sorted { $0.value > $1.value }.prefix(10)))
        }

        return MemorySummary(totalFacts: total, byLayer: byLayer, byCategory: byCategory, recentFacts: recent, topTags: topTags, pendingCompaction: pending)
    }

    public static func search(
        userId: String,
        query: String,
        dbURL: URL,
        limit: Int = 10,
        layer: MemoryLayer? = nil
    ) throws -> [MemorySearchResult] {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedQuery.isEmpty {
            let facts = try listFacts(userId: userId, dbURL: dbURL, layer: layer, limit: limit)
            return facts.map { MemorySearchResult(fact: $0, score: $0.salienceScore, matchReason: "recent") }
        }
        guard FileManager.default.fileExists(atPath: dbURL.path) else { return [] }
        var db: OpaquePointer?
        guard sqlite3_open_v2(dbURL.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let db else { return [] }
        defer { sqlite3_close(db) }
        _ = try ensureSchema(db: db)

        if let fts = try? searchFTS(userId: userId, query: trimmedQuery, db: db, limit: limit, layer: layer), !fts.isEmpty {
            return fts
        }

        let pattern = "%" + trimmedQuery.replacingOccurrences(of: "\"", with: "\"") + "%"
        var args: [Any] = [userId, pattern, pattern]
        var whereSQL = "user_id = ? AND (content LIKE ? OR context LIKE ?)"
        if let layer { whereSQL += " AND layer = ?"; args.append(layer.rawValue) }

        let sql = """
            SELECT id, user_id, content, context, layer, category, workspace_id,
                   tags, salience_score, source_session_id, source_message_id, pinned_at,
                   identity_key, expires_at, last_accessed_at, access_count, created_at, updated_at
            FROM \(tableName)
            WHERE \(whereSQL)
            ORDER BY salience_score DESC, access_count DESC
            LIMIT ?
            """

        let facts = try Self.query(db: db, sql: sql, args: args + [limit])
        return facts.map { fact in
            let reason = Self.matchReason(for: fact, query: trimmedQuery)
            return MemorySearchResult(fact: fact, score: fact.salienceScore, matchReason: reason)
        }
    }

    /// Search facts filtered to a specific category (e.g. `"rag_document"` for RAG retrieval).
    public static func searchByCategory(
        query: String,
        category: String,
        dbURL: URL,
        limit: Int = 5
    ) throws -> [MemoryFact] {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedQuery.isEmpty, FileManager.default.fileExists(atPath: dbURL.path) else { return [] }
        var db: OpaquePointer?
        guard sqlite3_open_v2(dbURL.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let db else { return [] }
        defer { sqlite3_close(db) }
        _ = try ensureSchema(db: db)

        let pattern = "%" + trimmedQuery + "%"
        let sql = """
            SELECT id, user_id, content, context, layer, category, workspace_id,
                   tags, salience_score, source_session_id, source_message_id, pinned_at,
                   identity_key, expires_at, last_accessed_at, access_count, created_at, updated_at
            FROM \(tableName)
            WHERE category = ? AND (content LIKE ? OR context LIKE ?)
            ORDER BY salience_score DESC, access_count DESC
            LIMIT ?
            """
        return try Self.query(db: db, sql: sql, args: [category, pattern, pattern, limit])
    }

    public static func facts(ids: [String], dbURL: URL) throws -> [MemoryFact] {
        guard !ids.isEmpty, FileManager.default.fileExists(atPath: dbURL.path) else { return [] }
        var db: OpaquePointer?
        guard sqlite3_open_v2(dbURL.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let db else { return [] }
        defer { sqlite3_close(db) }
        _ = try ensureSchema(db: db)
        var byID: [String: MemoryFact] = [:]
        let chunkSize = 64
        var start = ids.startIndex
        while start < ids.endIndex {
            let end = ids.index(start, offsetBy: chunkSize, limitedBy: ids.endIndex) ?? ids.endIndex
            let slice = Array(ids[start..<end])
            let placeholders = Array(repeating: "?", count: slice.count).joined(separator: ",")
            let sql = """
                SELECT id, user_id, content, context, layer, category, workspace_id,
                       tags, salience_score, source_session_id, source_message_id, pinned_at,
                       identity_key, expires_at, last_accessed_at, access_count, created_at, updated_at
                FROM \(tableName)
                WHERE id IN (\(placeholders))
                """
            for fact in try query(db: db, sql: sql, args: slice) {
                byID[fact.id] = fact
            }
            start = end
        }
        return ids.compactMap { byID[$0] }
    }

    public static func deleteFact(id: String, dbURL: URL) throws -> Bool {
        guard FileManager.default.fileExists(atPath: dbURL.path) else { return false }
        var db: OpaquePointer?
        guard sqlite3_open_v2(dbURL.path, &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK, let db else { return false }
        defer { sqlite3_close(db) }
        _ = try ensureSchema(db: db)
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "DELETE FROM \(tableName) WHERE id = ?", -1, &stmt, nil) == SQLITE_OK, let stmt else {
            return false
        }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, id)
        guard sqlite3_step(stmt) == SQLITE_DONE else { return false }
        let removed = sqlite3_changes(db) > 0
        sqlite3_exec(db, "DELETE FROM memory_hybrid_fts WHERE fact_id = '\(id.replacingOccurrences(of: "'", with: "''"))';", nil, nil, nil)
        return removed
    }

    public static func deleteAllForUser(userId: String, dbURL: URL) throws -> Int {
        guard FileManager.default.fileExists(atPath: dbURL.path) else { return 0 }
        let ids = (try? listFacts(userId: userId, dbURL: dbURL, limit: 10_000).map(\.id)) ?? []
        var db: OpaquePointer?
        guard sqlite3_open_v2(dbURL.path, &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK, let db else {
            throw MemorySQLiteError.openFailed
        }
        defer { sqlite3_close(db) }
        _ = try ensureSchema(db: db)
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "DELETE FROM \(tableName) WHERE user_id = ?", -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw MemorySQLiteError.prepareFailed
        }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, userId)
        _ = sqlite3_step(stmt)
        let removed = Int(sqlite3_changes(db))
        for id in ids {
            let safe = id.replacingOccurrences(of: "'", with: "''")
            sqlite3_exec(db, "DELETE FROM memory_hybrid_fts WHERE fact_id = '\(safe)';", nil, nil, nil)
        }
        return removed
    }

    public static func pinFact(id: String, dbURL: URL, pinned: Bool) throws -> Bool {
        guard let existing = try facts(ids: [id], dbURL: dbURL).first else { return false }
        let updated = existing.updating(
            layer: pinned ? .pinned : .episode,
            pinnedAt: pinned ? .some(Date()) : .some(nil)
        )
        try storeFact(updated, dbURL: dbURL)
        return true
    }

    public static func updateFact(id: String, content: String?, category: String?, dbURL: URL) throws -> Bool {
        guard let existing = try facts(ids: [id], dbURL: dbURL).first else { return false }
        let updated = existing.updating(content: content, category: category)
        try storeFact(updated, dbURL: dbURL)
        return true
    }

    // MARK: - Private

    static func ensureSchema(db: OpaquePointer) throws {
        let names = try fetchTableNames(db: db)
        if names == nil || !(names?.contains(tableName) ?? false) {
            sqlite3_exec(db, createTableSQL, nil, nil, nil)
            sqlite3_exec(db, createIndexesSQL, nil, nil, nil)
        }
        sqlite3_exec(
            db,
            """
            CREATE VIRTUAL TABLE IF NOT EXISTS memory_hybrid_fts USING fts5(
                fact_id UNINDEXED,
                content,
                context
            );
            """,
            nil, nil, nil
        )
    }

    private static func upsertFTS(db: OpaquePointer, fact: MemoryFact) {
        let safeId = fact.id.replacingOccurrences(of: "'", with: "''")
        sqlite3_exec(db, "DELETE FROM memory_hybrid_fts WHERE fact_id = '\(safeId)';", nil, nil, nil)
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(
            db,
            "INSERT INTO memory_hybrid_fts(fact_id, content, context) VALUES (?, ?, ?)",
            -1,
            &stmt,
            nil
        ) == SQLITE_OK, let stmt else { return }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, fact.id)
        bindText(stmt, 2, fact.content)
        optionalBindText(stmt, 3, fact.context)
        _ = sqlite3_step(stmt)
    }

    private static func searchFTS(
        userId: String,
        query searchText: String,
        db: OpaquePointer,
        limit: Int,
        layer: MemoryLayer?
    ) throws -> [MemorySearchResult] {
        guard let match = MemoryHybridSearch.ftsQuery(from: searchText) else { return [] }
        var sql = """
            SELECT m.id, m.user_id, m.content, m.context, m.layer, m.category, m.workspace_id,
                   m.tags, m.salience_score, m.source_session_id, m.source_message_id, m.pinned_at,
                   m.identity_key, m.expires_at, m.last_accessed_at, m.access_count, m.created_at, m.updated_at
            FROM memory_hybrid_fts f
            JOIN \(tableName) m ON m.id = f.fact_id
            WHERE m.user_id = ? AND f MATCH ?
            """
        var args: [Any] = [userId, match]
        if let layer {
            sql += " AND m.layer = ?"
            args.append(layer.rawValue)
        }
        sql += " LIMIT ?"
        args.append(limit)
        let facts = try Self.query(db: db, sql: sql, args: args)
        return facts.enumerated().map { index, fact in
            MemorySearchResult(fact: fact, score: 1.0 / Double(index + 1), matchReason: "fts")
        }
    }

    private static var upsertSQL: String {
        """
        INSERT INTO \(tableName) (
            id, user_id, content, context, layer, category, workspace_id,
            tags, salience_score, source_session_id, source_message_id, pinned_at,
            identity_key, expires_at, last_accessed_at, access_count, created_at, updated_at
        ) VALUES (
            ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?
        ) ON CONFLICT(id) DO UPDATE SET
            content = excluded.content,
            context = excluded.context,
            layer = excluded.layer,
            category = excluded.category,
            workspace_id = excluded.workspace_id,
            tags = excluded.tags,
            salience_score = excluded.salience_score,
            source_session_id = excluded.source_session_id,
            source_message_id = excluded.source_message_id,
            pinned_at = excluded.pinned_at,
            identity_key = excluded.identity_key,
            expires_at = excluded.expires_at,
            last_accessed_at = excluded.last_accessed_at,
            access_count = excluded.access_count,
            updated_at = excluded.updated_at
        """
    }

    private static var createTableSQL: String {
        """
        CREATE TABLE \(tableName) (
            id TEXT PRIMARY KEY,
            user_id TEXT NOT NULL,
            content TEXT NOT NULL,
            context TEXT,
            layer TEXT NOT NULL DEFAULT 'episode',
            category TEXT NOT NULL DEFAULT 'general',
            workspace_id TEXT,
            tags TEXT,
            salience_score REAL NOT NULL DEFAULT 0.5,
            source_session_id TEXT,
            source_message_id TEXT,
            pinned_at TEXT,
            identity_key TEXT,
            expires_at TEXT,
            last_accessed_at TEXT NOT NULL,
            access_count INTEGER NOT NULL DEFAULT 0,
            created_at TEXT NOT NULL,
            updated_at TEXT NOT NULL
        );
        """
    }

    private static var createIndexesSQL: String {
        """
        CREATE INDEX IF NOT EXISTS idx_mh_user ON \(tableName)(user_id);
        CREATE INDEX IF NOT EXISTS idx_mh_layer ON \(tableName)(layer);
        CREATE INDEX IF NOT EXISTS idx_mh_workspace ON \(tableName)(workspace_id);
        CREATE INDEX IF NOT EXISTS idx_mh_updated ON \(tableName)(updated_at);
        CREATE INDEX IF NOT EXISTS idx_mh_salience ON \(tableName)(salience_score);
        """
    }

    private static func fetchTableNames(db: OpaquePointer) throws -> [String]? {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT name FROM sqlite_master WHERE type='table'", -1, &stmt, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(stmt) }
        var names: [String] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let raw = sqlite3_column_text(stmt, 0) { names.append(String(cString: raw)) }
        }
        return names
    }

    private static func count(db: OpaquePointer, sql: String, args: [Any]) throws -> Int {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return 0 }
        defer { sqlite3_finalize(stmt) }
        Self.bindArgs(stmt, args)
        guard sqlite3_step(stmt) == SQLITE_ROW else { return 0 }
        return Int(sqlite3_column_int64(stmt, 0))
    }

    private static func query(db: OpaquePointer, sql: String, args: [Any] = []) throws -> [MemoryFact] {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return [] }
        defer { sqlite3_finalize(stmt) }
        Self.bindArgs(stmt, args)
        var results: [MemoryFact] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let fact = Self.rowToMemoryFact(stmt) { results.append(fact) }
        }
        return results
    }

    private static func bindArgs(_ stmt: OpaquePointer?, _ args: [Any]) {
        for (idx, arg) in args.enumerated() {
            let i = Int32(idx) + 1
            switch arg {
            case let s as String: bindText(stmt, i, s)
            case let d as Double: sqlite3_bind_double(stmt, i, d)
            case let n as Int: sqlite3_bind_int64(stmt, i, Int64(n))
            default: sqlite3_bind_null(stmt, i)
            }
        }
    }

    private static func rowToMemoryFact(_ stmt: OpaquePointer) -> MemoryFact? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        func text(_ idx: Int32) -> String? {
            sqlite3_column_text(stmt, idx).map { String(cString: $0) }
        }
        func optionalDate(_ idx: Int32) -> Date? {
            guard let raw = text(idx), !raw.isEmpty else { return nil }
            return formatter.date(from: raw) ?? Self.fallbackDate(raw)
        }
        func tags() -> [String] {
            guard let raw = text(7),
                  let data = raw.data(using: .utf8),
                  let decoded = try? JSONSerialization.jsonObject(with: data) as? [String] else { return [] }
            return decoded
        }

        return MemoryFact(
            id: text(0) ?? UUID().uuidString,
            userId: text(1) ?? SessionPersistence.defaultUserId,
            content: text(2) ?? "",
            context: text(3),
            layer: MemoryLayer(rawValue: text(4) ?? "episode") ?? .episode,
            category: text(5) ?? "general",
            workspaceId: text(6),
            tags: tags(),
            salienceScore: sqlite3_column_double(stmt, 8),
            sourceSessionId: text(9),
            sourceMessageId: text(10),
            pinnedAt: optionalDate(11),
            identityKey: text(12),
            expiresAt: optionalDate(13),
            lastAccessedAt: optionalDate(14) ?? Date(),
            accessCount: Int(sqlite3_column_int64(stmt, 15)),
            createdAt: optionalDate(16) ?? Date(),
            updatedAt: optionalDate(17) ?? Date()
        )
    }

    private static func optionalBindText(_ stmt: OpaquePointer?, _ idx: Int32, _ value: String?) {
        guard let value = value else { sqlite3_bind_null(stmt, idx); return }
        bindText(stmt, idx, value)
    }

    private static func optionalBindJSON(_ stmt: OpaquePointer?, _ idx: Int32, _ value: [String]) {
        guard let data = try? JSONSerialization.data(withJSONObject: value, options: []),
              let raw = String(data: data, encoding: .utf8) else {
            sqlite3_bind_null(stmt, idx); return
        }
        bindText(stmt, idx, raw)
    }

    private static func matchReason(for fact: MemoryFact, query: String) -> String {
        let lower = query.lowercased()
        if fact.content.lowercased().contains(lower) { return "content match" }
        if let context = fact.context?.lowercased(), context.contains(lower) { return "context match" }
        if fact.tags.contains(where: { $0.lowercased().contains(lower) }) { return "tag match" }
        return "general relevance"
    }

    private static func fallbackDate(_ s: String) -> Date? {
        let isoFrac = ISO8601DateFormatter()
        isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = isoFrac.date(from: s) { return d }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        return iso.date(from: s)
    }
}

// MARK: - Salience Scoring

public enum MemorySalienceScorer: Sendable {
    public static func score(content: String, context: String?, layer: MemoryLayer) -> Double {
        var score = 0.5
        let wordCount = content.split(separator: " ").count
        let lowered = content.lowercased()
        if wordCount >= 8 { score += 0.15 }
        if wordCount >= 20 { score += 0.10 }
        if let ctx = context, !ctx.isEmpty { score += 0.10 }
        if layer == .identity { score += 0.20 }
        if layer == .pinned { score += 0.15 }
        if lowered.contains("remember") || lowered.contains("important") || lowered.contains("always") { score += 0.15 }
        if lowered.contains("prefer") || lowered.contains("don't") || lowered.contains("never") { score += 0.10 }
        return min(score, 1.0)
    }
}

// MARK: - Background Compaction

public enum MemoryCompactor: Sendable {
    private static let compactionIntervalHours: TimeInterval = 24 * 7
    private static let salienceThreshold: Double = 0.25
    private static let staleDays: TimeInterval = 7

    public static func needsCompaction(dbURL: URL) -> Bool {
        let marker = dbURL.deletingLastPathComponent().appendingPathComponent("memory_compaction.marker")
        guard let last = try? String(contentsOf: marker),
              let date = ISO8601DateFormatter().date(from: last) else { return true }
        return Date().timeIntervalSince(date) > compactionIntervalHours
    }

    public static func markCompacted(dbURL: URL) {
        let marker = dbURL.deletingLastPathComponent().appendingPathComponent("memory_compaction.marker")
        let now = iso8601String(Date())
        try? now.write(toFile: marker.path, atomically: true, encoding: .utf8)
    }

    public static func compact(userId: String, dbURL: URL) throws -> Int {
        guard FileManager.default.fileExists(atPath: dbURL.path) else { return 0 }
        var db: OpaquePointer?
        guard sqlite3_open_v2(dbURL.path, &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK, let db else { return 0 }
        defer { sqlite3_close(db) }

        _ = try HybridMemoryStore.ensureSchema(db: db)

        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, """
            DELETE FROM \(HybridMemoryStore.tableName)
            WHERE user_id = ?
              AND layer = 'episode'
              AND salience_score < ?
              AND updated_at < datetime('now', ?)
              AND id NOT IN (SELECT id FROM \(HybridMemoryStore.tableName) WHERE user_id = ? AND layer IN ('identity', 'pinned'))
            """, -1, &stmt, nil) == SQLITE_OK
        else { return 0 }
        defer { sqlite3_finalize(stmt) }

        let days = "-\(Int(staleDays)) days"
        bindText(stmt, 1, userId)
        sqlite3_bind_double(stmt, 2, salienceThreshold)
        bindText(stmt, 3, days)
        bindText(stmt, 4, userId)
        _ = sqlite3_step(stmt)
        let removed = sqlite3_changes(db)
        markCompacted(dbURL: dbURL)
        return Int(removed)
    }
}

// MARK: - Minimal SQLite helpers (local to this module)

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

private func bindText(_ stmt: OpaquePointer?, _ idx: Int32, _ value: String) {
    _ = value.withCString { c in
        sqlite3_bind_text(stmt, idx, c, -1, SQLITE_TRANSIENT)
    }
}

private func iso8601String(_ date: Date) -> String {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return formatter.string(from: date)
}
