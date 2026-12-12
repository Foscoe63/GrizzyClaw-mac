import Foundation

/// Built-in shell execution for agents (`grizzyclaw.shell_exec`). Working directory is confined to
/// Allowed Directories; output and runtime are capped. Approval is enforced by `ToolApprovalPolicy`.
public enum BuiltinShellService {
    public static let defaultTimeoutSeconds = 30
    public static let maxTimeoutSeconds = 300
    public static let maxOutputBytes = 64 * 1024

    /// Commands refused outright regardless of approval.
    static let blockedTokens: Set<String> = ["sudo", "su", "doas", "shutdown", "reboot", "halt", "mkfs", "diskutil", "launchctl"]

    static let safeReadOnly: Set<String> = [
        "ls", "pwd", "whoami", "date", "echo", "which", "uname", "id", "hostname", "df", "cat", "head", "tail", "wc",
    ]

    private static let metacharacters = CharacterSet(charactersIn: ";|&<>`$(){}\n\\\"'*?~")

    /// True for a single read-only command with no shell metacharacters (eligible to skip approval).
    public static func isSafeReadOnly(_ command: String) -> Bool {
        let t = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, t.rangeOfCharacter(from: metacharacters) == nil else { return false }
        guard let first = t.split(whereSeparator: \.isWhitespace).first else { return false }
        return safeReadOnly.contains(String(first))
    }

    /// Returns a reason string when the command must not run.
    public static func blockReason(for command: String) -> String? {
        let words = command
            .components(separatedBy: CharacterSet(charactersIn: " \t\n;|&()`"))
            .map { ($0 as NSString).lastPathComponent }
        if let hit = words.first(where: { blockedTokens.contains($0) }) {
            return "`\(hit)` is blocked in the built-in shell."
        }
        let flat = command.replacingOccurrences(of: "  ", with: " ")
        if flat.contains("rm -rf /") && !flat.contains("rm -rf /tmp") || flat.contains("rm -rf ~") || flat.contains(":(){") {
            return "Destructive command pattern blocked."
        }
        return nil
    }

    public static func run(
        command: String,
        cwd: String?,
        timeoutSeconds: Int?,
        config: UserConfigSnapshot? = nil
    ) -> [String: Any] {
        let cmd = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cmd.isEmpty else { return ["ok": false, "error": "Empty command."] }
        if let reason = blockReason(for: cmd) { return ["ok": false, "error": reason] }

        let allowed = AllowedDirectoriesPolicy.effectiveDirectories(from: config)
        let workDir: URL
        do {
            let raw = (cwd?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
                ?? allowed.first ?? NSHomeDirectory()
            workDir = try AllowedDirectoriesPolicy.validateAccess(to: raw, allowedDirectories: allowed)
        } catch {
            return ["ok": false, "error": "cwd rejected: \(error.localizedDescription)"]
        }

        let timeout = min(max(1, timeoutSeconds ?? defaultTimeoutSeconds), maxTimeoutSeconds)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-c", cmd]
        process.currentDirectoryURL = workDir
        var env = ProcessInfo.processInfo.environment
        env["TERM"] = "dumb"
        process.environment = env
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        process.standardInput = FileHandle.nullDevice

        let buffer = OutputBuffer(limit: maxOutputBytes)
        pipe.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            if !d.isEmpty { buffer.append(d) }
        }

        let started = Date()
        do { try process.run() } catch {
            pipe.fileHandleForReading.readabilityHandler = nil
            return ["ok": false, "error": "Failed to start: \(error.localizedDescription)"]
        }
        var timedOut = false
        let deadline = Date().addingTimeInterval(TimeInterval(timeout))
        while process.isRunning {
            if Date() > deadline {
                timedOut = true
                process.terminate()
                Thread.sleep(forTimeInterval: 0.5)
                if process.isRunning { kill(process.processIdentifier, SIGKILL) }
                break
            }
            Thread.sleep(forTimeInterval: 0.05)
        }
        process.waitUntilExit()
        Thread.sleep(forTimeInterval: 0.1)
        pipe.fileHandleForReading.readabilityHandler = nil
        let (output, wasTruncated) = buffer.snapshot()

        var result: [String: Any] = [
            "ok": !timedOut && process.terminationStatus == 0,
            "exit_code": Int(process.terminationStatus),
            "output": output,
            "cwd": workDir.path,
            "duration_ms": Int(Date().timeIntervalSince(started) * 1000),
        ]
        if timedOut { result["error"] = "Timed out after \(timeout)s and was terminated." }
        if wasTruncated { result["truncated"] = true }
        return result
    }
}

private final class OutputBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()
    private var truncated = false
    private let limit: Int
    init(limit: Int) { self.limit = limit }

    func append(_ d: Data) {
        lock.lock(); defer { lock.unlock() }
        let room = max(0, limit - data.count)
        if d.count > room { truncated = true }
        data.append(d.prefix(room))
    }

    func snapshot() -> (String, Bool) {
        lock.lock(); defer { lock.unlock() }
        return (String(decoding: data, as: UTF8.self), truncated)
    }
}
