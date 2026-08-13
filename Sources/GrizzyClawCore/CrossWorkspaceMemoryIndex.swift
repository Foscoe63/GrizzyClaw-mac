import Foundation

/// One memory row from any workspace (legacy `memory_items` plus hybrid facts).
public struct CrossWorkspaceMemoryHit: Identifiable, Sendable {
    public let workspaceId: String
    public let workspaceName: String
    public let item: MemoryItemRow
    public let layer: MemoryLayer?
    public let dbURL: URL

    public var id: String { "\(workspaceId)|\(item.id)" }

    public init(
        workspaceId: String,
        workspaceName: String,
        item: MemoryItemRow,
        layer: MemoryLayer? = nil,
        dbURL: URL
    ) {
        self.workspaceId = workspaceId
        self.workspaceName = workspaceName
        self.item = item
        self.layer = layer
        self.dbURL = dbURL
    }
}

public enum CrossWorkspaceMemoryIndex {
    public static func browse(
        workspaces: [(id: String, name: String, dbURL: URL)],
        userId: String,
        query: String = "",
        limitPerWorkspace: Int = 40
    ) throws -> [CrossWorkspaceMemoryHit] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var hits: [CrossWorkspaceMemoryHit] = []
        for ws in workspaces {
            let legacy = (try? WorkspaceMemorySQLite.listMemories(
                userId: userId,
                limit: limitPerWorkspace,
                category: nil,
                dbURL: ws.dbURL
            )) ?? []
            for row in legacy where matches(row.content, needle: needle) {
                hits.append(
                    CrossWorkspaceMemoryHit(
                        workspaceId: ws.id,
                        workspaceName: ws.name,
                        item: row,
                        layer: nil,
                        dbURL: ws.dbURL
                    )
                )
            }
            let hybrid = (try? HybridMemoryStore.listFacts(
                userId: userId,
                dbURL: ws.dbURL,
                limit: limitPerWorkspace
            )) ?? []
            for fact in hybrid where matches(fact.content, needle: needle) {
                hits.append(
                    CrossWorkspaceMemoryHit(
                        workspaceId: ws.id,
                        workspaceName: ws.name,
                        item: MemoryItemRow(
                            id: fact.id,
                            userId: fact.userId,
                            content: fact.content,
                            category: fact.category,
                            createdAt: fact.createdAt
                        ),
                        layer: fact.layer,
                        dbURL: ws.dbURL
                    )
                )
            }
        }
        return hits.sorted { lhs, rhs in
            let l = lhs.item.createdAt ?? .distantPast
            let r = rhs.item.createdAt ?? .distantPast
            return l > r
        }
    }

    private static func matches(_ content: String, needle: String) -> Bool {
        guard !needle.isEmpty else { return true }
        return content.lowercased().contains(needle)
    }
}
