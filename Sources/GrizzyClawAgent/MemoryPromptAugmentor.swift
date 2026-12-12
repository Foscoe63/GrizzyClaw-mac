import Foundation
import GrizzyClawCore

/// Injects hybrid memory facts into the system prompt so the model can use them without tools.
public enum MemoryPromptAugmentor {
    public static func suffix(
        userId: String = SessionPersistence.defaultUserId,
        workspace: WorkspaceRecord,
        query: String,
        maxFacts: Int = 8,
        embedding: EmbeddingClient.Config? = nil
    ) async -> String {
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
        if selected.count < maxFacts, !trimmedQuery.isEmpty {
            var textIDs: [String] = []
            if let hits = try? HybridMemoryStore.search(
                userId: userId,
                query: trimmedQuery,
                dbURL: dbURL,
                limit: maxFacts * 2
            ) {
                textIDs = hits.map(\.fact.id)
            }
            var vectorIDs: [String] = []
            if let embedding {
                let recent = (try? HybridMemoryStore.listFacts(
                    userId: userId,
                    dbURL: dbURL,
                    layer: .episode,
                    limit: 48
                )) ?? []
                await MemoryEmbeddingIndexer.ensureIndexed(
                    facts: recent,
                    dbURL: dbURL,
                    config: embedding,
                    limit: 24
                )
                if let queryVec = try? await EmbeddingClient.embed(trimmedQuery, config: embedding),
                   !queryVec.isEmpty,
                   let hits = try? MemoryVectorIndex.search(query: queryVec, dbURL: dbURL, limit: maxFacts * 2)
                {
                    vectorIDs = hits.map(\.factId)
                }
            }
            let fused = MemoryHybridSearch.reciprocalRankFusion(
                textIDs: textIDs,
                vectorIDs: vectorIDs,
                limit: maxFacts
            )
            if !fused.isEmpty {
                let facts = (try? HybridMemoryStore.facts(ids: fused, dbURL: dbURL)) ?? []
                append(facts)
            } else if let hits = try? HybridMemoryStore.search(
                userId: userId,
                query: trimmedQuery,
                dbURL: dbURL,
                limit: maxFacts
            ) {
                append(hits.map(\.fact))
            }
        }
        if selected.count < maxFacts,
                  let recent = try? HybridMemoryStore.listFacts(
                      userId: userId,
                      dbURL: dbURL,
                      layer: .episode,
                      limit: maxFacts
                  )
        {
            append(recent)
        }

        if selected.count < maxFacts, !trimmedQuery.isEmpty,
           let legacy = try? WorkspaceMemorySQLite.searchMemories(
               userId: userId,
               query: trimmedQuery,
               limit: maxFacts,
               dbURL: dbURL
           )
        {
            append(legacy.map { row in
                MemoryFact(id: row.id, userId: row.userId, content: row.content, category: row.category)
            })
        }

        // RAG document retrieval — separate from regular memory facts.
        var ragChunks: [MemoryFact] = []
        if !trimmedQuery.isEmpty {
            if let ragHits = try? HybridMemoryStore.searchByCategory(
                query: trimmedQuery,
                category: "rag_document",
                dbURL: dbURL,
                limit: 5
            ) {
                ragChunks = ragHits
            }
        }

        guard !selected.isEmpty || !ragChunks.isEmpty else { return "" }

        var lines: [String] = []

        if !selected.isEmpty {
            lines.append("## Persistent memory")
            lines.append("These are stored facts for this workspace. Prefer them over guessing when relevant.")
            for fact in selected.prefix(maxFacts) {
                let layer = fact.layer.rawValue
                let category = fact.category.trimmingCharacters(in: .whitespacesAndNewlines)
                let label = category.isEmpty ? layer : "\(layer)/\(category)"
                lines.append("- [\(label)] \(fact.content)")
            }
        }

        if !ragChunks.isEmpty {
            lines.append("")
            lines.append("## Relevant documents")
            lines.append("The following excerpts were retrieved from locally indexed documents. Use them to inform your response.")
            for chunk in ragChunks {
                let source = chunk.context?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "unknown"
                lines.append("")
                lines.append("### \(source)")
                lines.append(chunk.content)
            }
        }

        return lines.joined(separator: "\n")
    }
}
