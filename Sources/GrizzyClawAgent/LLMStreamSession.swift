import Foundation

/// Owns a dedicated `URLSession` for one streaming request so `invalidateAndCancel()` tears down in-flight loads promptly when the user stops generation.
public final class LLMStreamSessionBox: @unchecked Sendable {
    private let lock = NSLock()
    private var session: URLSession?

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
