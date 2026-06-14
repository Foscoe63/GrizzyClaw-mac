import Foundation

public enum AsyncTimeoutError: LocalizedError, Sendable {
    case timedOut(seconds: Int)

    public var errorDescription: String? {
        switch self {
        case .timedOut(let seconds):
            return "Operation timed out after \(seconds) seconds."
        }
    }
}

public enum AsyncTimeout {
    /// Runs `operation` and throws ``AsyncTimeoutError`` when `seconds` elapses. `0` or negative disables timeout.
    public static func withTimeout<T: Sendable>(
        seconds: Int,
        operation: @escaping @Sendable () async throws -> T
    ) async throws -> T {
        guard seconds > 0 else {
            return try await operation()
        }
        return try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask {
                try await operation()
            }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(seconds) * 1_000_000_000)
                throw AsyncTimeoutError.timedOut(seconds: seconds)
            }
            guard let result = try await group.next() else {
                throw AsyncTimeoutError.timedOut(seconds: seconds)
            }
            group.cancelAll()
            return result
        }
    }
}
