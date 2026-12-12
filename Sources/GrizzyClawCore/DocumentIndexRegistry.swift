import Foundation
import SQLite3

/// Tracks which files have been indexed for RAG, their content hashes, and chunk counts.
/// Stored in the same per-workspace SQLite database as the memory system.
public enum DocumentIndexRegistry {
    /// One indexed file entry.
    public struct Entry: Sendable {
        public let id: String
        public let workspaceId: String
        public let filePath: String
        public let fileHash: String
        public let chunkCount: Int
        public let indexedAt: String
        public let fileSize: Int64
    }

    /// A folder registered for indexing.
    public struct Folder: Codable, Sendable, Identifiable {
        public var id: String
        public var workspaceId: String
        public var path: String
        public var recursive: Bool
        public var includeGlobs: [String]
        public var excludeGlobs: [String]
        public var addedAt: String

        public init(id: String = UUID().uuidString, workspaceId: String, path: String, recursive: Bool = true,
                    includeGlobs: [String] = ["*.md", "*.txt", "*.swift", "*.py", "*.js", "*.ts", "*.rs", "*.go", "*.java", "*.c", "*.cpp", "*.h", "*.rb", "*.sh", "*.yaml", "*.yml", "*.json", "*.toml", "*.xml", "*.html", "*.css", "*.pdf"],
                    excludeGlobs: [String] = [".git", "node_modules", ".build", "__pycache__", ".venv", "*.pyc", ".DS_Store"],
                    addedAt: String? = nil) {
            self.id = id
            self.workspaceId = workspaceId
            self.path = path
            self.recursive = recursive
            self.includeGlobs = includeGlobs
            self.excludeGlobs = excludeGlobs
            self.addedAt = addedAt ?? ISO8601DateFormatter().string(from: Date())
        }
    }

    // MARK: - Schema

    public static func ensureSchema(db: OpaquePointer) throws {
        let sql = """
            CREATE TABLE IF NOT EXISTS document_index_registry (
                id TEXT PRIMARY KEY,
                workspace_id TEXT NOT NULL,
                file_path TEXT NOT NULL,
                file_hash TEXT NOT NULL,
                chunk_count INTEGER NOT NULL DEFAULT 0,
                indexed_at TEXT NOT NULL,
                file_size INTEGER DEFAULT 0,
                UNIQUE(workspace_id, file_path)
            );
            CREATE INDEX IF NOT EXISTS idx_dir_workspace ON document_index_registry(workspace_id);
            CREATE INDEX IF NOT EXISTS idx_dir_path ON document_index_registry(file_path);
            """
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else {
            throw MemorySQLiteError.prepareFailed
        }
    }

    // MARK: - CRUD

    public static func upsert(entry: Entry, dbURL: URL) throws {
        var db: OpaquePointer?
        guard sqlite3_open_v2(dbURL.path, &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK, let db else {
            throw MemorySQLiteError.openFailed
        }
        defer { sqlite3_close(db) }
        try ensureSchema(db: db)

        let sql = """
            INSERT INTO document_index_registry (id, workspace_id, file_path, file_hash, chunk_count, indexed_at, file_size)
            VALUES (?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(workspace_id, file_path) DO UPDATE SET
                file_hash = excluded.file_hash,
                chunk_count = excluded.chunk_count,
                indexed_at = excluded.indexed_at,
                file_size = excluded.file_size
            """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            throw MemorySQLiteError.prepareFailed
        }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, (entry.id as NSString).utf8String, -1, nil)
        sqlite3_bind_text(stmt, 2, (entry.workspaceId as NSString).utf8String, -1, nil)
        sqlite3_bind_text(stmt, 3, (entry.filePath as NSString).utf8String, -1, nil)
        sqlite3_bind_text(stmt, 4, (entry.fileHash as NSString).utf8String, -1, nil)
        sqlite3_bind_int(stmt, 5, Int32(entry.chunkCount))
        sqlite3_bind_text(stmt, 6, (entry.indexedAt as NSString).utf8String, -1, nil)
        sqlite3_bind_int64(stmt, 7, entry.fileSize)
        guard sqlite3_step(stmt) == SQLITE_DONE else {
            throw MemorySQLiteError.prepareFailed
        }
    }

    public static func lookup(workspaceId: String, filePath: String, dbURL: URL) throws -> Entry? {
        guard FileManager.default.fileExists(atPath: dbURL.path) else { return nil }
        var db: OpaquePointer?
        guard sqlite3_open_v2(dbURL.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let db else {
            return nil
        }
        defer { sqlite3_close(db) }
        let sql = "SELECT id, workspace_id, file_path, file_hash, chunk_count, indexed_at, file_size FROM document_index_registry WHERE workspace_id = ? AND file_path = ?"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, (workspaceId as NSString).utf8String, -1, nil)
        sqlite3_bind_text(stmt, 2, (filePath as NSString).utf8String, -1, nil)
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
        return rowToEntry(stmt)
    }

    public static func allEntries(workspaceId: String, dbURL: URL) throws -> [Entry] {
        guard FileManager.default.fileExists(atPath: dbURL.path) else { return [] }
        var db: OpaquePointer?
        guard sqlite3_open_v2(dbURL.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let db else {
            return []
        }
        defer { sqlite3_close(db) }
        let sql = "SELECT id, workspace_id, file_path, file_hash, chunk_count, indexed_at, file_size FROM document_index_registry WHERE workspace_id = ? ORDER BY indexed_at DESC"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, (workspaceId as NSString).utf8String, -1, nil)
        var results: [Entry] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            results.append(rowToEntry(stmt))
        }
        return results
    }

    public static func deleteEntry(workspaceId: String, filePath: String, dbURL: URL) throws {
        var db: OpaquePointer?
        guard sqlite3_open_v2(dbURL.path, &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK, let db else {
            throw MemorySQLiteError.openFailed
        }
        defer { sqlite3_close(db) }
        let sql = "DELETE FROM document_index_registry WHERE workspace_id = ? AND file_path = ?"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, (workspaceId as NSString).utf8String, -1, nil)
        sqlite3_bind_text(stmt, 2, (filePath as NSString).utf8String, -1, nil)
        sqlite3_step(stmt)
    }

    public static func deleteAllEntries(workspaceId: String, dbURL: URL) throws {
        var db: OpaquePointer?
        guard sqlite3_open_v2(dbURL.path, &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK, let db else {
            throw MemorySQLiteError.openFailed
        }
        defer { sqlite3_close(db) }
        let sql = "DELETE FROM document_index_registry WHERE workspace_id = ?"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, (workspaceId as NSString).utf8String, -1, nil)
        sqlite3_step(stmt)
    }

    // MARK: - Folders persistence

    private static var foldersURL: URL {
        GrizzyClawPaths.userDataDirectory.appendingPathComponent("rag_folders.json")
    }

    public static func loadFolders() -> [Folder] {
        guard FileManager.default.fileExists(atPath: foldersURL.path),
              let data = try? Data(contentsOf: foldersURL),
              let folders = try? JSONDecoder().decode([Folder].self, from: data) else {
            return []
        }
        return folders
    }

    public static func saveFolders(_ folders: [Folder]) throws {
        let data = try JSONEncoder().encode(folders)
        try data.write(to: foldersURL, options: .atomic)
    }

    public static func addFolder(_ folder: Folder) throws {
        var folders = loadFolders()
        folders.removeAll { $0.id == folder.id }
        folders.append(folder)
        try saveFolders(folders)
    }

    public static func removeFolder(id: String) throws {
        var folders = loadFolders()
        folders.removeAll { $0.id == id }
        try saveFolders(folders)
    }

    // MARK: - Private

    private static func rowToEntry(_ stmt: OpaquePointer?) -> Entry {
        Entry(
            id: String(cString: sqlite3_column_text(stmt, 0)),
            workspaceId: String(cString: sqlite3_column_text(stmt, 1)),
            filePath: String(cString: sqlite3_column_text(stmt, 2)),
            fileHash: String(cString: sqlite3_column_text(stmt, 3)),
            chunkCount: Int(sqlite3_column_int(stmt, 4)),
            indexedAt: String(cString: sqlite3_column_text(stmt, 5)),
            fileSize: sqlite3_column_int64(stmt, 6)
        )
    }
}
