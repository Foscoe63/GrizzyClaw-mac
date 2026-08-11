import Foundation

/// Builds the user message sent to the agent for a folder-watcher run.
public enum FolderWatcherPromptBuilder {
    /// Manual “run once” or FS-triggered runs. Always includes the watch path so the model
    /// knows which folder to act on (instructions alone are often ambiguous).
    public static func userMessage(
        watcher: FolderWatcherRecord,
        changedPaths: [String],
        manual: Bool
    ) -> String {
        var parts: [String] = []
        let name = watcher.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty {
            parts.append("[Folder watcher: \(name)]")
        } else {
            parts.append("[Folder watcher]")
        }

        let path = (watcher.watchPath as NSString).expandingTildeInPath
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !path.isEmpty {
            parts.append("Watch path: \(path)")
        }

        let uniquePaths = Self.dedupePreservingOrder(
            changedPaths.map { ($0 as NSString).expandingTildeInPath }
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        )
        if uniquePaths.isEmpty {
            if manual {
                parts.append("Trigger: manual run once (no specific file changes). Act on the watch path above.")
            } else {
                parts.append("Trigger: filesystem changes were detected, but no concrete paths were retained. Act on the watch path above.")
            }
        } else {
            parts.append("Changed paths:")
            for p in uniquePaths.prefix(40) {
                parts.append("- \(p)")
            }
            if uniquePaths.count > 40 {
                parts.append("- …and \(uniquePaths.count - 40) more")
            }
        }

        let instructions = watcher.instructions.trimmingCharacters(in: .whitespacesAndNewlines)
        if !instructions.isEmpty {
            parts.append("")
            parts.append("Instructions:")
            parts.append(instructions)
        }

        return parts.joined(separator: "\n")
    }

    private static func dedupePreservingOrder(_ items: [String]) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for item in items where seen.insert(item).inserted {
            out.append(item)
        }
        return out
    }
}
