import Foundation
import GrizzyClawCore

/// Injects hybrid memory facts into the system prompt so the model can use them without tools.
public enum MemoryPromptAugmentor {
    public static func suffix(
        userId: String = SessionPersistence.defaultUserId,
        workspace: WorkspaceRecord,
        query: String,
        maxFacts: Int = 8
    ) -> String {
        let dbURL = workspace.memoryDatabaseURL()
        guard FileManager.default.fileExists(atPath: dbURL.path) else { return "" }

        var selected: [MemoryFact] = []
        var seenIDs = Set<String>()

        func append(_ facts: [MemoryFact]) {
            for fact in facts {
                guard seenIDs.insert(fact.id).inserted else { continue }
                selected.append(fact)
                if selected.count >= maxFacts { return }
            }
        }

        if let identity = try? HybridMemoryStore.listFacts(
            userId: userId,
            dbURL: dbURL,
            layer: .identity,
            limit: 4
        ) {
            append(identity)
        }
        if selected.count < maxFacts,
           let pinned = try? HybridMemoryStore.listFacts(
               userId: userId,
               dbURL: dbURL,
               layer: .pinned,
               limit: 4
           )
        {
            append(pinned)
        }

        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if selected.count < maxFacts, !trimmedQuery.isEmpty,
           let hits = try? HybridMemoryStore.search(
               userId: userId,
               query: trimmedQuery,
               dbURL: dbURL,
               limit: maxFacts
           )
        {
            append(hits.map(\.fact))
        } else if selected.count < maxFacts,
                  let recent = try? HybridMemoryStore.listFacts(
                      userId: userId,
                      dbURL: dbURL,
                      layer: .episode,
                      limit: maxFacts
                  )
        {
            append(recent)
        }

        guard !selected.isEmpty else { return "" }

        var lines: [String] = [
            "## Persistent memory",
            "These are stored facts for this workspace. Prefer them over guessing when relevant.",
        ]
        for fact in selected.prefix(maxFacts) {
            let layer = fact.layer.rawValue
            let category = fact.category.trimmingCharacters(in: .whitespacesAndNewlines)
            let label = category.isEmpty ? layer : "\(layer)/\(category)"
            lines.append("- [\(label)] \(fact.content)")
        }
        return lines.joined(separator: "\n")
    }
}
