import Foundation
import os

/// Unified `os.Logger` surface; errors always log; verbose lines only when `setDebugEnabled(true)` (typically from `config.yaml` `debug:`).
public enum GrizzyClawLog {
    private static let logger = Logger(subsystem: "com.grizzyclaw.mac", category: "GrizzyClaw")
    private nonisolated(unsafe) static var debugEnabled = false
    private nonisolated(unsafe) static var emittedDebugModeHint = false
    private static let fileLock = NSLock()

    public static func setDebugEnabled(_ enabled: Bool) {
        debugEnabled = enabled
        guard enabled, !emittedDebugModeHint else { return }
        emittedDebugModeHint = true
        logger.info(
            "GrizzyClaw debug mode on — GrizzyClawLog.debug lines use Logger.debug. In Terminal: log stream --predicate 'subsystem == \"com.grizzyclaw.mac\"' --level debug"
        )
    }

    public static func error(_ message: String) {
        logger.error("\(message, privacy: .public)")
        appendToFile(level: "error", message: message)
    }

    public static func info(_ message: String) {
        logger.info("\(message, privacy: .public)")
        appendToFile(level: "info", message: message)
    }

    public static func debug(_ message: String) {
        guard debugEnabled else { return }
        logger.debug("\(message, privacy: .public)")
        appendToFile(level: "debug", message: message)
    }

    public static func logFileURL() -> URL { GrizzyClawPaths.logFile }

    public static func exportLog(to destination: URL) throws {
        let src = GrizzyClawPaths.logFile
        guard FileManager.default.fileExists(atPath: src.path) else {
            try "GrizzyClaw log is empty.\n".write(to: destination, atomically: true, encoding: .utf8)
            return
        }
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.copyItem(at: src, to: destination)
    }

    public static func appendToFile(level: String, message: String) {
        let line = "\(iso8601Now()) [\(level)] \(redact(message))\n"
        fileLock.lock()
        defer { fileLock.unlock() }
        do {
            let dir = GrizzyClawPaths.logFile.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let url = GrizzyClawPaths.logFile
            if FileManager.default.fileExists(atPath: url.path) {
                let handle = try FileHandle(forWritingTo: url)
                defer { try? handle.close() }
                try handle.seekToEnd()
                if let data = line.data(using: .utf8) {
                    try handle.write(contentsOf: data)
                }
            } else {
                try line.write(to: url, atomically: true, encoding: .utf8)
            }
        } catch {
            // Avoid recursion into error() which also appends.
        }
    }

    private static func iso8601Now() -> String {
        ISO8601DateFormatter().string(from: Date())
    }

    private static func redact(_ message: String) -> String {
        var out = message
        for key in ["api_key", "apikey", "token", "secret", "password", "authorization"] {
            if out.lowercased().contains(key) {
                out = out.replacingOccurrences(of: #"(?i)(api[_-]?key|token|secret|password|authorization)\s*[:=]\s*\S+"#, with: "$1=***", options: .regularExpression)
                break
            }
        }
        return out
    }
}
