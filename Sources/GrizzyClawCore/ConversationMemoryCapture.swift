import Foundation

/// A durable fact extracted from a user utterance for the workspace memory stores.
public struct MemoryCandidate: Equatable, Sendable {
    public var content: String
    public var layer: MemoryLayer
    public var category: String
    public var identityKey: String?

    public init(
        content: String,
        layer: MemoryLayer,
        category: String,
        identityKey: String? = nil
    ) {
        self.content = content
        self.layer = layer
        self.category = category
        self.identityKey = identityKey
    }
}

/// Extracts and persists identity / preference / explicit-remember facts.
/// Does not dump greetings, questions, or tool transcripts into SQLite.
public enum ConversationMemoryCapture {
    public static func isMemoryEnabled(workspace: WorkspaceRecord) -> Bool {
        workspace.config?.bool(forKey: "memory_enabled") ?? true
    }

    public static func shouldSkipUserId(_ userId: String) -> Bool {
        userId.hasPrefix("scheduled_") || userId.hasPrefix("watcher_")
    }

    /// Heuristic extractors used by chat ingest and tests. At most one candidate per utterance.
    public static func candidates(from text: String) -> [MemoryCandidate] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        if shouldIgnore(trimmed) { return [] }

        let (body, hadRememberPrefix) = stripRememberPrefix(trimmed)
        guard !body.isEmpty else { return [] }
        if body.hasSuffix("?"), !hadRememberPrefix { return [] }

        if let name = extractName(from: body) {
            return [
                MemoryCandidate(
                    content: "User's name is \(name)",
                    layer: .identity,
                    category: "identity",
                    identityKey: "name"
                ),
            ]
        }

        if looksLikePreference(body) {
            return [
                MemoryCandidate(
                    content: body,
                    layer: .identity,
                    category: "preferences"
                ),
            ]
        }

        if hadRememberPrefix, wordCount(body) >= 3 {
            return [
                MemoryCandidate(
                    content: body,
                    layer: .pinned,
                    category: "general"
                ),
            ]
        }

        return []
    }

    /// Best-effort ingest after a chat turn. Failures are swallowed so memory never blocks the agent.
    public static func ingestUserUtterance(
        _ text: String,
        userId: String,
        workspace: WorkspaceRecord,
        sourceSessionId: String? = nil
    ) {
        guard isMemoryEnabled(workspace: workspace), !shouldSkipUserId(userId) else { return }
        let found = candidates(from: text)
        guard !found.isEmpty else { return }
        _ = try? persist(
            candidates: found,
            userId: userId,
            workspace: workspace,
            sourceSessionId: sourceSessionId
        )
    }

    @discardableResult
    public static func persistExplicit(
        content: String,
        userId: String,
        workspace: WorkspaceRecord,
        layer: MemoryLayer = .pinned,
        category: String = "general",
        sourceSessionId: String? = nil
    ) throws -> Int {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return 0 }
        let found = candidates(from: trimmed)
        let toStore: [MemoryCandidate]
        if found.isEmpty {
            toStore = [
                MemoryCandidate(content: trimmed, layer: layer, category: category),
            ]
        } else {
            toStore = found
        }
        return try persist(
            candidates: toStore,
            userId: userId,
            workspace: workspace,
            sourceSessionId: sourceSessionId
        )
    }

    @discardableResult
    public static func persist(
        candidates: [MemoryCandidate],
        userId: String,
        workspace: WorkspaceRecord,
        sourceSessionId: String? = nil
    ) throws -> Int {
        guard !candidates.isEmpty else { return 0 }
        let dbURL = workspace.memoryDatabaseURL()
        try WorkspaceMemoryDatabase.ensureReady(at: dbURL)

        let existingHybrid = (try? HybridMemoryStore.listFacts(userId: userId, dbURL: dbURL, limit: 200)) ?? []
        let existingLegacy = (try? WorkspaceMemorySQLite.listMemories(
            userId: userId,
            limit: 200,
            category: nil,
            dbURL: dbURL
        )) ?? []
        var known = Set(
            (existingHybrid.map(\.content) + existingLegacy.map(\.content))
                .map(normalizedContent)
        )

        var stored = 0
        for candidate in candidates {
            let content = candidate.content.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !content.isEmpty else { continue }
            let key = normalizedContent(content)
            guard known.insert(key).inserted else { continue }

            var id = UUID().uuidString
            if let identityKey = candidate.identityKey,
               let prior = existingHybrid.first(where: { $0.identityKey == identityKey })
            {
                id = prior.id
                known.remove(normalizedContent(prior.content))
            }

            let salience = MemorySalienceScorer.score(
                content: content,
                context: workspace.id,
                layer: candidate.layer
            )
            try HybridMemoryStore.storeFact(
                MemoryFact(
                    id: id,
                    userId: userId,
                    content: content,
                    layer: candidate.layer,
                    category: candidate.category,
                    workspaceId: workspace.id,
                    salienceScore: salience,
                    sourceSessionId: sourceSessionId,
                    identityKey: candidate.identityKey
                ),
                dbURL: dbURL
            )
            let updated = (try? WorkspaceMemorySQLite.updateMemory(
                id: id,
                content: content,
                category: candidate.category,
                dbURL: dbURL
            )) ?? false
            if !updated {
                try WorkspaceMemorySQLite.addMemory(
                    id: id,
                    userId: userId,
                    content: content,
                    category: candidate.category,
                    dbURL: dbURL
                )
            }
            stored += 1
        }
        return stored
    }

    @discardableResult
    public static func forgetMatching(
        query: String,
        userId: String,
        workspace: WorkspaceRecord
    ) throws -> Int {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return 0 }
        let dbURL = workspace.memoryDatabaseURL()
        guard FileManager.default.fileExists(atPath: dbURL.path) else { return 0 }

        var removed = 0
        var seen = Set<String>()
        let hybrid = (try? HybridMemoryStore.listFacts(userId: userId, dbURL: dbURL, limit: 500)) ?? []
        let legacy = (try? WorkspaceMemorySQLite.listMemories(
            userId: userId,
            limit: 500,
            category: nil,
            dbURL: dbURL
        )) ?? []
        let ids = hybrid.filter { $0.content.localizedCaseInsensitiveContains(needle) }.map(\.id)
            + legacy.filter { $0.content.localizedCaseInsensitiveContains(needle) }.map(\.id)
        for id in ids where seen.insert(id).inserted {
            if (try? WorkspaceMemorySQLite.deleteMemory(id: id, dbURL: dbURL)) == true {
                removed += 1
            }
        }
        return removed
    }

    public static func recentSummaries(
        userId: String,
        workspace: WorkspaceRecord,
        limit: Int = 8
    ) throws -> [String] {
        let dbURL = workspace.memoryDatabaseURL()
        try WorkspaceMemoryDatabase.ensureReady(at: dbURL)
        let hybrid = try HybridMemoryStore.listFacts(userId: userId, dbURL: dbURL, limit: limit)
        if !hybrid.isEmpty {
            return hybrid.prefix(limit).map(\.content)
        }
        return try WorkspaceMemorySQLite.listMemories(
            userId: userId,
            limit: limit,
            category: nil,
            dbURL: dbURL
        ).map(\.content)
    }

    // MARK: - Heuristics

    private static let noisePhrases: Set<String> = [
        "hi", "hello", "hey", "thanks", "thank you", "ok", "okay", "yes", "no",
        "sure", "k", "yo", "sup", "good morning", "good night", "gm", "gn",
    ]

    private static func shouldIgnore(_ text: String) -> Bool {
        if text.hasPrefix("TOOL_CALL") { return true }
        if text.hasPrefix("[Tool") { return true }
        if text.localizedCaseInsensitiveContains("this message is from an automated") { return true }
        let lower = text.lowercased()
        if noisePhrases.contains(lower) { return true }
        if wordCount(text) < 3, !looksLikePreference(text), extractName(from: text) == nil {
            return true
        }
        return false
    }

    private static func stripRememberPrefix(_ text: String) -> (body: String, hadPrefix: Bool) {
        let pattern = #"^(?:please\s+)?(?:remember(?:\s+that|\s+this:?|\s+this)?|don'?t forget(?:\s+that)?)\s+"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return (text, false)
        }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: range), match.range.length > 0,
              let swiftRange = Range(match.range, in: text)
        else {
            return (text, false)
        }
        let body = String(text[swiftRange.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        return (body, true)
    }

    private static func extractName(from text: String) -> String? {
        let pattern = #"(?:my name is|i(?:'m| am) called|call me)\s+(.+)"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: range),
              match.numberOfRanges >= 2,
              let cap = Range(match.range(at: 1), in: text)
        else { return nil }
        var name = String(text[cap]).trimmingCharacters(in: .whitespacesAndNewlines)
        if let period = name.firstIndex(of: ".") {
            name = String(name[..<period])
        }
        let words = name.split(whereSeparator: { $0.isWhitespace }).prefix(4)
        name = words.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        guard name.count >= 2, name.count <= 60 else { return nil }
        return name
    }

    private static func looksLikePreference(_ text: String) -> Bool {
        let lower = text.lowercased()
        let markers = [
            "i prefer", "i always", "i never", "i like", "i love",
            "i dislike", "i hate", "i don't like", "i do not like",
            "please always", "please never",
        ]
        guard markers.contains(where: lower.contains) else { return false }
        return wordCount(text) >= 4
    }

    private static func wordCount(_ text: String) -> Int {
        text.split(whereSeparator: { $0.isWhitespace }).count
    }

    private static func normalizedContent(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
    }
}
