import Foundation

/// One message in `~/.grizzyclaw/sessions/{workspace}_{user}.json` (Python `AgentCore._save_session`).
public struct PersistedChatArtifact: Codable, Sendable, Equatable {
    public var id: String?
    public var kind: String
    public var title: String
    public var language: String?
    public var content: String
    public var filePath: String?

    public init(
        id: String? = nil,
        kind: String,
        title: String,
        language: String? = nil,
        content: String,
        filePath: String? = nil
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.language = language
        self.content = content
        self.filePath = filePath
    }

    public func asJSONObject() -> [String: Any] {
        var out: [String: Any] = [
            "kind": kind,
            "title": title,
            "content": content,
        ]
        if let id { out["id"] = id }
        if let language, !language.isEmpty { out["language"] = language }
        if let filePath, !filePath.isEmpty { out["file_path"] = filePath }
        return out
    }

    public static func fromJSONObject(_ dict: [String: Any]) -> PersistedChatArtifact? {
        let kind = (dict["kind"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let title = (dict["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let content = dict["content"] as? String ?? ""
        guard !kind.isEmpty || !content.isEmpty || !(dict["file_path"] as? String ?? "").isEmpty else {
            return nil
        }
        return PersistedChatArtifact(
            id: dict["id"] as? String,
            kind: kind.isEmpty ? "text" : kind,
            title: title.isEmpty ? "Artifact" : title,
            language: dict["language"] as? String,
            content: content,
            filePath: dict["file_path"] as? String
        )
    }
}

public struct PersistedChatTurn: Codable, Sendable, Equatable {
    public var role: String
    public var content: String
    /// Local image paths for user turns with multimodal attachments (`image_paths` in JSON).
    public var imagePaths: [String]?
    public var reasoning: String?
    public var artifacts: [PersistedChatArtifact]?

    public init(
        role: String,
        content: String,
        imagePaths: [String]? = nil,
        reasoning: String? = nil,
        artifacts: [PersistedChatArtifact]? = nil
    ) {
        self.role = role
        self.content = content
        self.imagePaths = imagePaths
        self.reasoning = reasoning
        self.artifacts = artifacts
    }

    /// Parses one turn from a session JSON object (`role`, `content`, optional `image_paths`).
    public static func fromSessionJSONObject(_ dict: [String: Any]) -> PersistedChatTurn? {
        let r = dict["role"] as? String ?? "user"
        let c = dict["content"] as? String ?? ""
        let paths = dict["image_paths"] as? [String]
        let normalized = paths?.filter { !$0.isEmpty }
        let reasoning = (dict["reasoning"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let artifactObjs = dict["artifacts"] as? [[String: Any]]
        let artifacts = artifactObjs?.compactMap { PersistedChatArtifact.fromJSONObject($0) }
        return PersistedChatTurn(
            role: r,
            content: c,
            imagePaths: (normalized?.isEmpty == false) ? normalized : nil,
            reasoning: (reasoning?.isEmpty == false) ? reasoning : nil,
            artifacts: (artifacts?.isEmpty == false) ? artifacts : nil
        )
    }
}

/// Read/write chat history compatible with the Python app (`gui_user` default).
public enum SessionPersistence {
    /// Default chat user id in the Python GUI (`main_window.py` / CLI).
    public static let defaultUserId = "gui_user"

    public enum SessionError: LocalizedError, Sendable {
        case invalidJSON(URL)

        public var errorDescription: String? {
            switch self {
            case .invalidJSON(let url):
                return "Could not read session file: \(url.path)"
            }
        }
    }

    public static func sessionFileURL(workspaceId: String, userId: String = defaultUserId) -> URL {
        let safeWs = safeSegment(workspaceId, fallback: "default")
        let safeUser = safeSegment(userId, fallback: "user")
        return GrizzyClawPaths.sessionsDirectory
            .appendingPathComponent("\(safeWs)_\(safeUser).json", isDirectory: false)
    }

    private static func safeSegment(_ raw: String, fallback: String) -> String {
        var s = raw.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "\\", with: "_")
        if s.isEmpty { s = fallback }
        if s.count > 64 { s = String(s.prefix(64)) }
        return s
    }

    /// Loads persisted turns; returns empty if missing, invalid, or persistence disabled by caller.
    public static func loadTurns(workspaceId: String, userId: String = defaultUserId) throws -> [PersistedChatTurn] {
        let url = sessionFileURL(workspaceId: workspaceId, userId: userId)
        guard FileManager.default.fileExists(atPath: url.path) else {
            return []
        }
        let data = try Data(contentsOf: url)
        let decoded = try JSONSerialization.jsonObject(with: data)
        guard let arr = decoded as? [[String: Any]] else {
            throw SessionError.invalidJSON(url)
        }
        return arr.compactMap { PersistedChatTurn.fromSessionJSONObject($0) }
    }

    public static func saveTurns(_ turns: [PersistedChatTurn], workspaceId: String, userId: String = defaultUserId) throws {
        try GrizzyClawPaths.ensureSessionsDirectoryExists()
        let url = sessionFileURL(workspaceId: workspaceId, userId: userId)
        let payload = turns.map { turn in
            var out: [String: Any] = ["role": turn.role, "content": turn.content]
            if let paths = turn.imagePaths, !paths.isEmpty {
                out["image_paths"] = paths
            }
            if let reasoning = turn.reasoning, !reasoning.isEmpty {
                out["reasoning"] = reasoning
            }
            if let artifacts = turn.artifacts, !artifacts.isEmpty {
                out["artifacts"] = artifacts.map { $0.asJSONObject() }
            }
            return out
        }
        let data = try JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted])
        try data.write(to: url, options: .atomic)
    }

    public static func clearFile(workspaceId: String, userId: String = defaultUserId) throws {
        let url = sessionFileURL(workspaceId: workspaceId, userId: userId)
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
        clearRecordedModificationDate(workspaceId: workspaceId)
    }

    // MARK: - Track A (mtime, archive)

    private static func mtimeStorageKey(workspaceId: String) -> String {
        "grizzy.sessionFileMtime.\(workspaceId)"
    }

    /// Current session file modification date, if the file exists.
    public static func fileModificationDate(workspaceId: String, userId: String = defaultUserId) -> Date? {
        let url = sessionFileURL(workspaceId: workspaceId, userId: userId)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let v = try? url.resourceValues(forKeys: [.contentModificationDateKey])
        return v?.contentModificationDate
    }

    /// Returns `true` if the file exists and its mtime differs from the last value recorded by this app (external or other writer).
    public static func hasSessionFileChangedSinceRecorded(workspaceId: String, userId: String = defaultUserId) -> Bool {
        guard let disk = fileModificationDate(workspaceId: workspaceId, userId: userId) else {
            return false
        }
        let prev = UserDefaults.standard.double(forKey: mtimeStorageKey(workspaceId: workspaceId))
        guard prev > 0 else { return false }
        return abs(disk.timeIntervalSince1970 - prev) > 0.001
    }

    /// Call after loading from disk or after saving so the next sync can detect external edits.
    public static func recordSessionFileModificationDate(workspaceId: String, userId: String = defaultUserId) {
        guard let d = fileModificationDate(workspaceId: workspaceId, userId: userId) else {
            UserDefaults.standard.removeObject(forKey: mtimeStorageKey(workspaceId: workspaceId))
            return
        }
        UserDefaults.standard.set(d.timeIntervalSince1970, forKey: mtimeStorageKey(workspaceId: workspaceId))
    }

    /// Clears the remembered mtime (e.g. after deleting the session file).
    public static func clearRecordedModificationDate(workspaceId: String) {
        UserDefaults.standard.removeObject(forKey: mtimeStorageKey(workspaceId: workspaceId))
    }

    /// Archives the current full transcript, then writes ``prefix`` as the new active session (conversation branch).
    @discardableResult
    public static func branchFromPrefix(
        _ prefix: [PersistedChatTurn],
        workspaceId: String,
        userId: String = defaultUserId
    ) throws -> URL? {
        let archived = try archiveCurrentSessionIfNonEmpty(workspaceId: workspaceId, userId: userId)
        try saveTurns(prefix, workspaceId: workspaceId, userId: userId)
        recordSessionFileModificationDate(workspaceId: workspaceId, userId: userId)
        return archived
    }

    /// Moves the active session file to a timestamped name in `sessions/` if it exists and is non-empty. Returns the archive URL, or `nil` if there was nothing to archive.
    public static func archiveCurrentSessionIfNonEmpty(workspaceId: String, userId: String = defaultUserId) throws -> URL? {
        let src = sessionFileURL(workspaceId: workspaceId, userId: userId)
        guard FileManager.default.fileExists(atPath: src.path) else { return nil }
        let turns = try loadTurns(workspaceId: workspaceId, userId: userId)
        guard !turns.isEmpty else { return nil }
        try GrizzyClawPaths.ensureSessionsDirectoryExists()
        let dest = archivedSessionURL(workspaceId: workspaceId, userId: userId)
        if FileManager.default.fileExists(atPath: dest.path) {
            try FileManager.default.removeItem(at: dest)
        }
        try FileManager.default.moveItem(at: src, to: dest)
        clearRecordedModificationDate(workspaceId: workspaceId)
        return dest
    }

    // MARK: - Archived session listing & search

    /// Metadata for one archived (or active) session file.
    public struct ArchivedSession: Identifiable, Sendable {
        public let id: String // filename
        public let url: URL
        public let workspaceId: String
        public let date: Date
        public let messageCount: Int
        public let preview: String // first user message (truncated)
    }

    /// A single search hit inside an archived session.
    public struct SessionSearchHit: Identifiable, Sendable {
        public let id: String // "\(filename):\(turnIndex)"
        public let session: ArchivedSession
        public let turnIndex: Int
        public let role: String
        public let matchSnippet: String
    }

    /// Lists all session files (active + archived) for a workspace, newest first.
    public static func listAllSessions(workspaceId: String, userId: String = defaultUserId) -> [ArchivedSession] {
        let dir = GrizzyClawPaths.sessionsDirectory
        let safeWs = safeSegment(workspaceId, fallback: "default")
        let safeUser = safeSegment(userId, fallback: "user")
        let prefix = "\(safeWs)_\(safeUser)"
        guard let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey]) else {
            return []
        }
        var results: [ArchivedSession] = []
        for fileURL in files {
            let name = fileURL.lastPathComponent
            guard name.hasPrefix(prefix), name.hasSuffix(".json") else { continue }
            guard let turns = try? loadTurnsFromURL(fileURL) else { continue }
            let mdate = (try? fileURL.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date.distantPast
            let firstUser = turns.first(where: { $0.role == "user" })?.content ?? ""
            let preview = String(firstUser.prefix(120))
            results.append(ArchivedSession(
                id: name,
                url: fileURL,
                workspaceId: workspaceId,
                date: mdate,
                messageCount: turns.count,
                preview: preview
            ))
        }
        results.sort { $0.date > $1.date }
        return results
    }

    /// Full-text search across all sessions for a workspace. Returns matching turns with snippets.
    public static func searchSessions(
        query: String,
        workspaceId: String,
        userId: String = defaultUserId,
        maxResults: Int = 50
    ) -> [SessionSearchHit] {
        let sessions = listAllSessions(workspaceId: workspaceId, userId: userId)
        let lowerQuery = query.lowercased()
        var hits: [SessionSearchHit] = []
        for session in sessions {
            guard let turns = try? loadTurnsFromURL(session.url) else { continue }
            for (i, turn) in turns.enumerated() {
                guard turn.content.localizedCaseInsensitiveContains(lowerQuery) else { continue }
                let snippet = Self.extractSnippet(from: turn.content, query: lowerQuery, radius: 80)
                hits.append(SessionSearchHit(
                    id: "\(session.id):\(i)",
                    session: session,
                    turnIndex: i,
                    role: turn.role,
                    matchSnippet: snippet
                ))
                if hits.count >= maxResults { return hits }
            }
        }
        return hits
    }

    /// Loads turns from an arbitrary session file URL.
    public static func loadTurnsFromURL(_ url: URL) throws -> [PersistedChatTurn] {
        let data = try Data(contentsOf: url)
        let decoded = try JSONSerialization.jsonObject(with: data)
        guard let arr = decoded as? [[String: Any]] else {
            throw SessionError.invalidJSON(url)
        }
        return arr.compactMap { PersistedChatTurn.fromSessionJSONObject($0) }
    }

    /// Extracts a snippet around the first match of `query` in `text`.
    private static func extractSnippet(from text: String, query: String, radius: Int) -> String {
        guard let range = text.range(of: query, options: .caseInsensitive) else {
            return String(text.prefix(radius * 2))
        }
        let center = text.distance(from: text.startIndex, to: range.lowerBound)
        let start = max(0, center - radius)
        let end = min(text.count, center + query.count + radius)
        let startIdx = text.index(text.startIndex, offsetBy: start)
        let endIdx = text.index(text.startIndex, offsetBy: end)
        var snippet = String(text[startIdx..<endIdx])
        if start > 0 { snippet = "…" + snippet }
        if end < text.count { snippet += "…" }
        return snippet
    }

    private static func archivedSessionURL(workspaceId: String, userId: String) -> URL {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        let stamp = f.string(from: Date())
        let safeWs = safeSegment(workspaceId, fallback: "default")
        let safeUser = safeSegment(userId, fallback: "user")
        return GrizzyClawPaths.sessionsDirectory
            .appendingPathComponent("\(safeWs)_\(safeUser)_archived_\(stamp).json", isDirectory: false)
    }
}
