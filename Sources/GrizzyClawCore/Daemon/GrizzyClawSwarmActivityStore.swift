import Foundation

/// Append-only swarm activity log (`swarm_history` gateway parity).
public enum GrizzyClawSwarmActivityStore {
    private static var logURL: URL {
        GrizzyClawPaths.userDataDirectory.appendingPathComponent("swarm_activity.jsonl", isDirectory: false)
    }

    public static func appendLine(_ line: String) {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        do {
            try GrizzyClawPaths.ensureUserDataDirectoryExists()
            let data = (trimmed + "\n").data(using: .utf8) ?? Data()
            if FileManager.default.fileExists(atPath: logURL.path) {
                let handle = try FileHandle(forWritingTo: logURL)
                defer { try? handle.close() }
                try handle.seekToEnd()
                try handle.write(contentsOf: data)
            } else {
                try data.write(to: logURL, options: .atomic)
            }
        } catch {
            GrizzyClawLog.error("swarm activity append failed: \(error.localizedDescription)")
        }
    }

    public static func recentLines(limit: Int) -> [String] {
        let cap = max(1, min(limit, 500))
        guard let text = try? String(contentsOf: logURL, encoding: .utf8) else { return [] }
        let lines = text.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
        if lines.count <= cap { return lines }
        return Array(lines.suffix(cap))
    }
}
