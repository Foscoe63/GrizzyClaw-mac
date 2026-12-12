import CommonCrypto
import Foundation
import PDFKit
import SQLite3

/// Indexes local files into the memory system as `MemoryFact` chunks for RAG retrieval.
public enum DocumentIndexer {
    /// Progress callback: (filesProcessed, totalFiles, currentFileName).
    public typealias ProgressHandler = @Sendable (Int, Int, String) -> Void

    /// Result of indexing a single folder.
    public struct IndexResult: Sendable {
        public let filesIndexed: Int
        public let filesSkipped: Int
        public let chunksCreated: Int
        public let errors: [String]

        public init(filesIndexed: Int, filesSkipped: Int, chunksCreated: Int, errors: [String]) {
            self.filesIndexed = filesIndexed
            self.filesSkipped = filesSkipped
            self.chunksCreated = chunksCreated
            self.errors = errors
        }
    }

    // MARK: - Chunking

    /// A single chunk of text extracted from a document.
    public struct Chunk: Sendable {
        public let text: String
        public let sourceFile: String
        public let chunkIndex: Int
    }

    /// Split text into chunks of approximately `targetTokens` tokens (~4 chars each) with overlap.
    public static func chunkText(
        _ text: String,
        sourceFile: String,
        targetTokens: Int = 512,
        overlapTokens: Int = 64
    ) -> [Chunk] {
        let targetChars = targetTokens * 4
        let overlapChars = overlapTokens * 4
        let stripped = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !stripped.isEmpty else { return [] }

        // For short texts, return as single chunk.
        if stripped.count <= targetChars {
            return [Chunk(text: stripped, sourceFile: sourceFile, chunkIndex: 0)]
        }

        var chunks: [Chunk] = []
        var offset = stripped.startIndex
        var chunkIndex = 0

        while offset < stripped.endIndex {
            let remaining = stripped.distance(from: offset, to: stripped.endIndex)
            let endDistance = min(targetChars, remaining)
            var endOffset = stripped.index(offset, offsetBy: endDistance)

            // Try to break at a paragraph or line boundary.
            if endOffset < stripped.endIndex {
                let window = stripped[offset..<endOffset]
                if let lastParagraph = window.range(of: "\n\n", options: .backwards) {
                    endOffset = lastParagraph.upperBound
                } else if let lastNewline = window.range(of: "\n", options: .backwards) {
                    let distFromStart = stripped.distance(from: offset, to: lastNewline.upperBound)
                    if distFromStart > targetChars / 3 {
                        endOffset = lastNewline.upperBound
                    }
                }
            }

            let chunkText = String(stripped[offset..<endOffset]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !chunkText.isEmpty {
                chunks.append(Chunk(text: chunkText, sourceFile: sourceFile, chunkIndex: chunkIndex))
                chunkIndex += 1
            }

            // Advance with overlap.
            let advanceDistance = stripped.distance(from: offset, to: endOffset)
            let stepBack = min(overlapChars, advanceDistance / 2)
            let nextOffset = stripped.index(endOffset, offsetBy: -stepBack, limitedBy: offset) ?? endOffset
            if nextOffset <= offset {
                // Prevent infinite loop.
                offset = endOffset
            } else {
                offset = nextOffset
            }
        }

        return chunks
    }

    // MARK: - Text extraction

    /// Extract text content from a file based on its extension.
    public static func extractText(from fileURL: URL) throws -> String {
        let ext = fileURL.pathExtension.lowercased()
        switch ext {
        case "pdf":
            return try extractPDFText(from: fileURL)
        default:
            // Plain text, code, markdown, etc.
            return try String(contentsOf: fileURL, encoding: .utf8)
        }
    }

    private static func extractPDFText(from fileURL: URL) throws -> String {
        guard let document = PDFDocument(url: fileURL) else {
            throw DocumentIndexError.pdfLoadFailed(fileURL.path)
        }
        var pages: [String] = []
        for i in 0..<document.pageCount {
            if let page = document.page(at: i), let text = page.string {
                pages.append(text)
            }
        }
        return pages.joined(separator: "\n\n")
    }

    // MARK: - Hashing

    public static func sha256(of data: Data) -> String {
        var hash = [UInt8](repeating: 0, count: Int(CC_SHA256_DIGEST_LENGTH))
        data.withUnsafeBytes { buffer in
            _ = CC_SHA256(buffer.baseAddress, CC_LONG(data.count), &hash)
        }
        return hash.map { String(format: "%02x", $0) }.joined()
    }

    public static func fileHash(at url: URL) throws -> String {
        let data = try Data(contentsOf: url)
        return sha256(of: data)
    }

    // MARK: - File discovery

    /// Walk a folder and return file URLs matching the include/exclude globs.
    public static func discoverFiles(
        folder: DocumentIndexRegistry.Folder
    ) throws -> [URL] {
        let fm = FileManager.default
        let expandedPath = (folder.path as NSString).expandingTildeInPath
        let rootURL = URL(fileURLWithPath: expandedPath)

        guard fm.fileExists(atPath: rootURL.path) else { return [] }

        var result: [URL] = []
        let options: FileManager.DirectoryEnumerationOptions = [.skipsHiddenFiles, .skipsPackageDescendants]

        if let enumerator = fm.enumerator(at: rootURL, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                                           options: options) {
            for case let fileURL as URL in enumerator {
                let relativePath = fileURL.path.replacingOccurrences(of: rootURL.path + "/", with: "")

                // Check exclude patterns.
                if folder.excludeGlobs.contains(where: { glob in matchesGlob(relativePath, pattern: glob) || matchesGlob(fileURL.lastPathComponent, pattern: glob) }) {
                    if fileURL.hasDirectoryPath {
                        enumerator.skipDescendants()
                    }
                    continue
                }

                // Skip directories.
                guard let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey]),
                      values.isRegularFile == true else {
                    if !folder.recursive, fileURL.hasDirectoryPath {
                        enumerator.skipDescendants()
                    }
                    continue
                }

                // Check include patterns.
                let included = folder.includeGlobs.isEmpty || folder.includeGlobs.contains(where: { glob in
                    matchesGlob(fileURL.lastPathComponent, pattern: glob)
                })

                if included {
                    result.append(fileURL)
                }
            }
        }

        return result
    }

    // MARK: - Indexing pipeline

    /// Index all files in a folder, storing chunks as MemoryFacts.
    /// - Parameters:
    ///   - folder: The folder configuration to index.
    ///   - dbURL: The workspace memory database URL.
    ///   - userId: User ID for memory facts.
    ///   - progress: Optional progress callback.
    /// - Returns: Summary of what was indexed.
    public static func indexFolder(
        folder: DocumentIndexRegistry.Folder,
        dbURL: URL,
        userId: String = "system",
        progress: ProgressHandler? = nil
    ) throws -> IndexResult {
        try WorkspaceMemoryDatabase.ensureReady(at: dbURL)
        ensureRegistrySchema(dbURL: dbURL)

        let files = try discoverFiles(folder: folder)
        var filesIndexed = 0
        var filesSkipped = 0
        var chunksCreated = 0
        var errors: [String] = []

        for (i, fileURL) in files.enumerated() {
            progress?(i, files.count, fileURL.lastPathComponent)

            do {
                let hash = try fileHash(at: fileURL)

                // Check if already indexed with same hash.
                if let existing = try DocumentIndexRegistry.lookup(
                    workspaceId: folder.workspaceId,
                    filePath: fileURL.path,
                    dbURL: dbURL
                ), existing.fileHash == hash {
                    filesSkipped += 1
                    continue
                }

                // Remove old chunks for this file.
                try removeChunksForFile(filePath: fileURL.path, dbURL: dbURL)

                // Extract and chunk.
                let text = try extractText(from: fileURL)
                let chunks = chunkText(text, sourceFile: fileURL.path)

                if chunks.isEmpty {
                    filesSkipped += 1
                    continue
                }

                // Store each chunk as a MemoryFact.
                let now = Date()
                let nowISO = ISO8601DateFormatter().string(from: now)
                for chunk in chunks {
                    let fact = MemoryFact(
                        id: UUID().uuidString,
                        userId: userId,
                        content: chunk.text,
                        context: "Source: \(fileURL.lastPathComponent) (chunk \(chunk.chunkIndex + 1)/\(chunks.count))",
                        layer: .episode,
                        category: "rag_document",
                        workspaceId: folder.workspaceId,
                        tags: ["rag", fileURL.pathExtension.lowercased()],
                        salienceScore: 0.6,
                        lastAccessedAt: now,
                        createdAt: now,
                        updatedAt: now
                    )
                    try HybridMemoryStore.storeFact(fact, dbURL: dbURL)
                }

                // Update registry.
                let fileSize = (try? FileManager.default.attributesOfItem(atPath: fileURL.path)[.size] as? Int64) ?? 0
                try DocumentIndexRegistry.upsert(
                    entry: DocumentIndexRegistry.Entry(
                        id: UUID().uuidString,
                        workspaceId: folder.workspaceId,
                        filePath: fileURL.path,
                        fileHash: hash,
                        chunkCount: chunks.count,
                        indexedAt: nowISO,
                        fileSize: fileSize
                    ),
                    dbURL: dbURL
                )

                filesIndexed += 1
                chunksCreated += chunks.count
            } catch {
                errors.append("\(fileURL.lastPathComponent): \(error.localizedDescription)")
            }
        }

        progress?(files.count, files.count, "Done")

        return IndexResult(
            filesIndexed: filesIndexed,
            filesSkipped: filesSkipped,
            chunksCreated: chunksCreated,
            errors: errors
        )
    }

    /// Remove all MemoryFacts for a specific source file (by context prefix).
    public static func removeChunksForFile(filePath: String, dbURL: URL) throws {
        var db: OpaquePointer?
        guard sqlite3_open_v2(dbURL.path, &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK, let db else {
            throw MemorySQLiteError.openFailed
        }
        defer { sqlite3_close(db) }

        // Delete from hybrid store where category is rag_document and context contains the file path.
        let fileName = (filePath as NSString).lastPathComponent
        let sql = "DELETE FROM memory_hybrid WHERE category = 'rag_document' AND context LIKE ?"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }
        let pattern = "%\(fileName)%"
        sqlite3_bind_text(stmt, 1, (pattern as NSString).utf8String, -1, nil)
        sqlite3_step(stmt)
    }

    // MARK: - Private helpers

    private static func ensureRegistrySchema(dbURL: URL) {
        var db: OpaquePointer?
        guard sqlite3_open_v2(dbURL.path, &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK, let db else { return }
        defer { sqlite3_close(db) }
        try? DocumentIndexRegistry.ensureSchema(db: db)
    }

    /// Simple glob matching supporting `*` wildcards.
    private static func matchesGlob(_ string: String, pattern: String) -> Bool {
        // Direct match.
        if string == pattern { return true }
        // Component match (e.g., ".git" matches path component).
        let components = string.split(separator: "/")
        if components.contains(where: { String($0) == pattern }) { return true }
        // Wildcard match (e.g., "*.md").
        if pattern.hasPrefix("*.") {
            let ext = String(pattern.dropFirst(2))
            return string.hasSuffix("." + ext)
        }
        if pattern.hasSuffix("/*") {
            let prefix = String(pattern.dropLast(2))
            return string.hasPrefix(prefix + "/") || string == prefix
        }
        return false
    }
}

public enum DocumentIndexError: LocalizedError, Sendable {
    case pdfLoadFailed(String)
    case fileNotReadable(String)

    public var errorDescription: String? {
        switch self {
        case .pdfLoadFailed(let path):
            return "Failed to load PDF: \(path)"
        case .fileNotReadable(let path):
            return "File not readable: \(path)"
        }
    }
}
