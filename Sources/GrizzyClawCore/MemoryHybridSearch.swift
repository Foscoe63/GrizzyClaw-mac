import Foundation

/// Reciprocal rank fusion for hybrid (FTS + vector) memory retrieval.
public enum MemoryHybridSearch {
    public static func reciprocalRankFusion(
        textIDs: [String],
        vectorIDs: [String],
        limit: Int,
        k: Double = 60
    ) -> [String] {
        var scores: [String: Double] = [:]
        for (index, id) in textIDs.enumerated() where !id.isEmpty {
            scores[id, default: 0] += 1.0 / (k + Double(index + 1))
        }
        for (index, id) in vectorIDs.enumerated() where !id.isEmpty {
            scores[id, default: 0] += 1.0 / (k + Double(index + 1))
        }
        return scores
            .sorted { lhs, rhs in
                if lhs.value == rhs.value { return lhs.key < rhs.key }
                return lhs.value > rhs.value
            }
            .prefix(max(0, limit))
            .map(\.key)
    }

    /// FTS5 MATCH query: quote tokens so `-` / `*` in model names do not break MATCH.
    public static func ftsQuery(from raw: String) -> String? {
        let tokens = raw
            .split(whereSeparator: { $0.isWhitespace || $0.isPunctuation })
            .map { String($0) }
            .filter { $0.count >= 2 }
        guard !tokens.isEmpty else { return nil }
        return tokens.prefix(8).map { token -> String in
            let safe = token.replacingOccurrences(of: "\"", with: "")
            return "\"\(safe)\""
        }.joined(separator: " ")
    }
}
