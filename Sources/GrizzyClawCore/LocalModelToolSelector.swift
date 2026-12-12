import Foundation

/// Trims the tool list sent to slow local models (MLX). Every tool schema is prefilled on every turn,
/// so 200+ tools cost ~30 s before the first token. Keeps a small always-on core, tools already used in
/// the conversation, and the best keyword matches for the latest user message.
public enum LocalModelToolSelector {
    public static let defaultLimit = 32

    /// Always sent: discovery/meta tools (so the model can `capabilities_search` for the rest) and basics.
    public static let coreToolNames: Set<String> = [
        "capabilities_search", "capabilities_load", "clarify", "complete", "todo",
        "read_file", "write_file", "list_directory", "list_allowed_directories",
    ]

    /// Words in the user message that point at tools whose names do not contain them.
    static let synonyms: [String: [String]] = [
        "email": ["gmail"], "mail": ["gmail"], "inbox": ["gmail"],
        "meeting": ["calendar"], "event": ["calendar"], "schedule": ["calendar", "scheduled"],
        "terminal": ["shell"], "command": ["shell"], "run": ["shell"], "bash": ["shell"],
        "folder": ["directory", "watcher", "file"], "directory": ["file"], "files": ["file"],
        "remember": ["memory"], "recall": ["memory"], "earlier": ["memory", "transcripts"],
        "search": ["web", "search"], "browse": ["browser", "web"], "website": ["browser", "web"],
        "chart": ["render_chart"], "plot": ["render_chart"],
        "agent": ["workspace", "subagent"], "server": ["mcp"], "tool": ["capabilities"],
    ]

    static func tokens(_ text: String) -> Set<String> {
        var out = Set<String>()
        var cur = ""
        for ch in text.lowercased() {
            if ch.isLetter || ch.isNumber { cur.append(ch) } else {
                if cur.count >= 3 { out.insert(cur) }
                cur = ""
            }
        }
        if cur.count >= 3 { out.insert(cur) }
        return out
    }

    static func score(_ tool: MCPToolDescriptor, server: String, words: Set<String>) -> Int {
        let nameParts = tokens(tool.name.replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: ".", with: " "))
        let nameLower = tool.name.lowercased()
        let serverLower = server.lowercased()
        var s = 0
        for w in words {
            let stem = String(w.prefix(max(4, min(w.count, 6))))
            for part in nameParts where part == w || (stem.count >= 4 && part.hasPrefix(stem)) { s += 3 }
            if serverLower.contains(w) { s += 2 }
            for syn in synonyms[w] ?? [] where nameLower.contains(syn) || serverLower.contains(syn) { s += 3 }
        }
        return s
    }

    /// - Parameters:
    ///   - usedToolNames: tools already called in this conversation (kept so follow-ups still work).
    public static func select(
        from discovery: MCPToolsDiscoveryResult,
        userMessage: String,
        usedToolNames: Set<String> = [],
        limit: Int = defaultLimit
    ) -> MCPToolsDiscoveryResult {
        let total = discovery.servers.values.reduce(0) { $0 + $1.count }
        guard total > limit else { return discovery }
        let words = tokens(userMessage)

        struct Row { let server: String; let tool: MCPToolDescriptor; let score: Int; let pinned: Bool }
        var rows: [Row] = []
        for (server, tools) in discovery.servers {
            for t in tools {
                let pinned = coreToolNames.contains(t.name) || usedToolNames.contains(t.name)
                rows.append(Row(server: server, tool: t, score: score(t, server: server, words: words), pinned: pinned))
            }
        }
        let pinned = rows.filter(\.pinned)
        let room = max(0, limit - pinned.count)
        let extra = rows.filter { !$0.pinned && $0.score > 0 }
            .sorted { ($0.score, $1.tool.name) > ($1.score, $0.tool.name) }
            .prefix(room)
        var by: [String: [MCPToolDescriptor]] = [:]
        for r in pinned + Array(extra) { by[r.server, default: []].append(r.tool) }
        for k in by.keys { by[k]?.sort { $0.name < $1.name } }
        return MCPToolsDiscoveryResult(servers: by, errorMessage: discovery.errorMessage)
    }
}
