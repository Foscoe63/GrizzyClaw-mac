import Foundation

/// Owns a dedicated `URLSession` for one streaming request so `invalidateAndCancel()` tears down in-flight loads promptly when the user stops generation.
public final class LLMStreamSessionBox: @unchecked Sendable {
    private let lock = NSLock()
    private var session: URLSession?
    /// Captured usage info from the last SSE chunk (OpenAI-style `usage` field).
    public var usageInfo: [String: Any]? = nil

    /// Mutable container for passing usage info through escaping closures (avoids `inout` capture issues).
    public final class UsageInfoContainer: @unchecked Sendable {
        public var info: [String: Any]? = nil
        public init() {}
    }

    /// Accumulates provider-native tool calls from streaming deltas.
    public final class NativeToolCallsContainer: @unchecked Sendable {
        public var calls: [NativeToolCall] = []
        public init() {}
    }

    /// Accumulates extended thinking / reasoning text (not mixed into assistant content).
    public final class ReasoningContainer: @unchecked Sendable {
        public var text: String = ""
        public init() {}

        public func append(_ chunk: String) {
            guard !chunk.isEmpty else { return }
            text += chunk
        }
    }

    /// Holds OpenAI / Anthropic tool definitions for one streaming request.
    public final class ProviderToolsContainer: @unchecked Sendable {
        public let tools: [[String: Any]]?
        public init(tools: [[String: Any]]?) {
            self.tools = tools
        }
    }

    /// Stateful LM Studio v1 `previous_response_id` across tool rounds.
    public final class LMStudioSessionState: @unchecked Sendable {
        public var previousResponseId: String?
        public init() {}
    }

    public init() {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 300
        c.timeoutIntervalForResource = 600
        lock.lock()
        session = URLSession(configuration: c)
        lock.unlock()
    }

    /// Returns nil after ``invalidate()`` — callers should treat that as cancellation, not trap.
    public func urlSession() -> URLSession? {
        lock.lock()
        defer { lock.unlock() }
        return session
    }

    /// Idempotent: safe to call from stream termination and from `defer` after the load completes.
    public func invalidate() {
        lock.lock()
        defer { lock.unlock() }
        session?.invalidateAndCancel()
        session = nil
    }
}
