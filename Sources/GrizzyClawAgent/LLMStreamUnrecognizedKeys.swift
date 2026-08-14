import Foundation

/// Detects strict JSON-schema 400s from llama.cpp / older LM Studio that reject OpenAI `tools`.
public enum LLMStreamUnrecognizedKeys {
    /// True when the server rejected the request because `tools` (or `tool_choice`) is not in its schema.
    public static func rejectsTools(_ body: String) -> Bool {
        let lower = body.lowercased()
        let mentionsTools = lower.contains("'tools'")
            || lower.contains("\"tools\"")
            || lower.contains(" tool_choice")
            || lower.contains("'tool_choice'")
            || lower.contains("\"tool_choice\"")
            || (lower.contains("tools") && (lower.contains("unrecognized_keys") || lower.contains("unknown parameter")))
        guard mentionsTools else { return false }
        return lower.contains("unrecognized")
            || lower.contains("unknown parameter")
            || lower.contains("unknown key")
            || lower.contains("unexpected key")
            || lower.contains("unrecognized_keys")
    }
}

/// Remembers OpenAI-compat endpoints that 400 on `tools` so later turns skip the extra round-trip.
public final class OpenAICompatToolCapability: @unchecked Sendable {
    public static let shared = OpenAICompatToolCapability()

    private let lock = NSLock()
    private var toolsUnsupportedURLs: Set<String> = []

    public init() {}

    public func allowsTools(on url: URL) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return !toolsUnsupportedURLs.contains(url.absoluteString)
    }

    public func markToolsUnsupported(on url: URL) {
        lock.lock()
        defer { lock.unlock() }
        toolsUnsupportedURLs.insert(url.absoluteString)
    }

    public func resetForTests() {
        lock.lock()
        defer { lock.unlock() }
        toolsUnsupportedURLs.removeAll()
    }
}
