import Foundation

/// Near-duplicate hybrid memory facts grouped for merge/delete UI.
public struct MemoryDedupeCluster: Identifiable, Sendable, Equatable {
    public let keep: MemoryFact
    public let duplicates: [MemoryFact]
    public let similarity: Double

    public var id: String { keep.id }
    public var allFacts: [MemoryFact] { [keep] + duplicates }
}

public enum MemoryDedupe {
    /// Groups facts whose token Jaccard similarity is at or above `threshold`.
    public static func clusters(from facts: [MemoryFact], threshold: Double = 0.82) -> [MemoryDedupeCluster] {
        let sorted = facts.sorted { lhs, rhs in
            if lhs.layer.priority != rhs.layer.priority {
                return lhs.layer.priority > rhs.layer.priority
            }
            if lhs.salienceScore != rhs.salienceScore {
                return lhs.salienceScore > rhs.salienceScore
            }
            return lhs.createdAt < rhs.createdAt
        }
        var used = Set<String>()
        var out: [MemoryDedupeCluster] = []
        for i in sorted.indices {
            let keep = sorted[i]
            if used.contains(keep.id) { continue }
            var dups: [MemoryFact] = []
            var best = 0.0
            for j in sorted.indices where j != i {
                let other = sorted[j]
                if used.contains(other.id) { continue }
                let sim = jaccard(keep.content, other.content)
                if sim >= threshold {
                    dups.append(other)
                    best = max(best, sim)
                }
            }
            guard !dups.isEmpty else { continue }
            used.insert(keep.id)
            for d in dups { used.insert(d.id) }
            out.append(MemoryDedupeCluster(keep: keep, duplicates: dups, similarity: best))
        }
        return out
    }

    /// Keeps `keep`, deletes duplicates, and appends dropped content as context when it adds unique tokens.
    public static func merge(cluster: MemoryDedupeCluster, dbURL: URL) throws {
        var extra: [String] = []
        if let ctx = cluster.keep.context, !ctx.isEmpty { extra.append(ctx) }
        for dup in cluster.duplicates {
            extra.append(dup.content)
            _ = try HybridMemoryStore.deleteFact(id: dup.id, dbURL: dbURL)
        }
        let mergedContext = extra
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
        let updated = MemoryFact(
            id: cluster.keep.id,
            userId: cluster.keep.userId,
            content: cluster.keep.content,
            context: mergedContext.isEmpty ? cluster.keep.context : mergedContext,
            layer: cluster.keep.layer,
            category: cluster.keep.category,
            workspaceId: cluster.keep.workspaceId,
            tags: cluster.keep.tags,
            salienceScore: min(1.0, cluster.keep.salienceScore + 0.05),
            sourceSessionId: cluster.keep.sourceSessionId,
            sourceMessageId: cluster.keep.sourceMessageId,
            pinnedAt: cluster.keep.pinnedAt,
            identityKey: cluster.keep.identityKey,
            expiresAt: cluster.keep.expiresAt,
            lastAccessedAt: Date(),
            accessCount: cluster.keep.accessCount + cluster.duplicates.count,
            createdAt: cluster.keep.createdAt,
            updatedAt: Date()
        )
        try HybridMemoryStore.storeFact(updated, dbURL: dbURL)
    }

    public static func jaccard(_ a: String, _ b: String) -> Double {
        let left = tokens(a)
        let right = tokens(b)
        if left.isEmpty, right.isEmpty { return 1 }
        if left.isEmpty || right.isEmpty { return 0 }
        let inter = left.intersection(right).count
        let union = left.union(right).count
        guard union > 0 else { return 0 }
        return Double(inter) / Double(union)
    }

    private static func tokens(_ text: String) -> Set<String> {
        let lowered = text.lowercased()
        let scalars = lowered.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : " " }
        return Set(String(scalars).split(whereSeparator: \.isWhitespace).map(String.init).filter { $0.count > 1 })
    }
}
