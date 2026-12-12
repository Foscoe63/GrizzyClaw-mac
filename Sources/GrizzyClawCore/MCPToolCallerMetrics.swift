import Foundation

/// Counters for native MCP vs Python fallback tool calls (observability / parity debugging).
@MainActor
public enum MCPToolCallerMetrics {
    public private(set) static var nativeSuccessCount: Int = 0
    public private(set) static var pythonFallbackCount: Int = 0

    public static var fallbackRatio: Double {
        let total = nativeSuccessCount + pythonFallbackCount
        guard total > 0 else { return 0 }
        return Double(pythonFallbackCount) / Double(total)
    }

    internal static func recordNativeSuccess() {
        nativeSuccessCount += 1
    }

    internal static func recordPythonFallback(reason: String) {
        pythonFallbackCount += 1
        GrizzyClawLog.error(
            "MCP Python fallback #\(pythonFallbackCount) (ratio \(String(format: "%.1f%%", fallbackRatio * 100))): \(reason)"
        )
    }

    internal static func resetForTesting() {
        nativeSuccessCount = 0
        pythonFallbackCount = 0
    }
}
