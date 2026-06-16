import Foundation

/// Persists scheduled-task agent output when the task message requests a file path.
public enum ScheduledTaskOutputDelivery {
    public enum Outcome: Sendable, Equatable {
        case notRequested
        case alreadyPresent(path: String)
        case wrote(path: String)
        case failed(String)
    }

    private static let pathPatterns: [String] = [
        #"(?i)(?:write|save)\s+(?:results?\s+)?(?:to|into|at)\s+([~./][^\s\"']+\.(?:md|markdown|txt|json|yaml|yml|csv))"#,
        #"(?i)(?:written|saved)\s+(?:to|into|at)\s+([~./][^\s\"']+\.(?:md|markdown|txt|json|yaml|yml|csv))"#,
    ]

    /// Extracts a filesystem path from phrases like "write results to ~/Documents/Security.md".
    public static func extractOutputPath(from message: String) -> String? {
        for pattern in pathPatterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            let range = NSRange(message.startIndex..<message.endIndex, in: message)
            guard let match = regex.firstMatch(in: message, range: range),
                  match.numberOfRanges > 1,
                  let capture = Range(match.range(at: 1), in: message)
            else { continue }
            let raw = String(message[capture]).trimmingCharacters(in: CharacterSet(charactersIn: ".,;:\"'"))
            if !raw.isEmpty { return raw }
        }
        return nil
    }

    /// Writes `content` to the path implied by `message` when the agent did not already create a substantial file.
    public static func deliverOutputIfRequested(message: String, content: String) -> Outcome {
        guard let rawPath = extractOutputPath(from: message) else { return .notRequested }
        let path = (rawPath as NSString).expandingTildeInPath
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .failed("empty agent result") }

        let fileManager = FileManager.default
        if fileManager.fileExists(atPath: path),
           let existing = try? String(contentsOfFile: path, encoding: .utf8),
           existing.trimmingCharacters(in: .whitespacesAndNewlines).count >= 50 {
            return .alreadyPresent(path: path)
        }

        let url = URL(fileURLWithPath: path, isDirectory: false)
        do {
            try fileManager.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try trimmed.write(to: url, atomically: true, encoding: .utf8)
            return .wrote(path: path)
        } catch {
            return .failed(error.localizedDescription)
        }
    }
}
