import Foundation

public struct PluginSandboxResult: Sendable, Equatable {
    public var exitCode: Int32
    public var stdout: String
    public var stderr: String

    public init(exitCode: Int32, stdout: String, stderr: String) {
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
    }
}

/// Runs user-installed plugin **executables** or `.dylib` (via `GrizzyClawCLI plugin-host`) in a temp cwd.
public enum PluginSandbox {
    public enum PluginTarget: Sendable, Equatable {
        case executable(URL)
        case dylib(URL)
    }

    public enum SandboxError: Error, LocalizedError, Equatable {
        case executableNotFound(String)
        case notExecutable(String)
        case dylibHostMissing(String)
        case timeout
        case invalidArguments

        public var errorDescription: String? {
            switch self {
            case .executableNotFound(let p): return "Plugin executable not found: \(p)"
            case .notExecutable(let p): return "Plugin is not executable: \(p)"
            case .dylibHostMissing(let p):
                return "Plugin dylib \(p) requires GrizzyClawCLI plugin-host (set GRIZZY_PLUGIN_HOST)."
            case .timeout: return "Plugin timed out."
            case .invalidArguments: return "Plugin arguments must not contain shell metacharacters."
            }
        }
    }

    public static func resolve(
        pluginId: String,
        pluginsRoot: URL = GrizzyClawPaths.pluginsDirectory
    ) throws -> PluginTarget {
        let safe = sanitizePluginId(pluginId)
        let dylib = pluginsRoot.appendingPathComponent("\(safe).dylib")
        if FileManager.default.fileExists(atPath: dylib.path) {
            return .dylib(dylib)
        }
        let candidates = [
            pluginsRoot.appendingPathComponent(safe),
            pluginsRoot.appendingPathComponent("\(safe).cli"),
            pluginsRoot.appendingPathComponent(safe).appendingPathComponent(safe),
        ]
        for url in candidates where FileManager.default.isExecutableFile(atPath: url.path) {
            return .executable(url)
        }
        throw SandboxError.executableNotFound(safe)
    }

    public static func resolveExecutable(
        pluginId: String,
        pluginsRoot: URL = GrizzyClawPaths.pluginsDirectory
    ) throws -> URL {
        switch try resolve(pluginId: pluginId, pluginsRoot: pluginsRoot) {
        case .executable(let url):
            return url
        case .dylib(let url):
            throw SandboxError.dylibHostMissing(url.path)
        }
    }

    public static func runPlugin(
        pluginId: String,
        tool: String,
        argumentsJSON: String,
        pluginsRoot: URL = GrizzyClawPaths.pluginsDirectory,
        timeoutSeconds: TimeInterval = 20
    ) throws -> PluginSandboxResult {
        switch try resolve(pluginId: pluginId, pluginsRoot: pluginsRoot) {
        case .executable(let url):
            return try runCLI(
                executable: url,
                arguments: [tool, argumentsJSON],
                timeoutSeconds: timeoutSeconds
            )
        case .dylib(let url):
            do {
                return try PluginDylibHost.invokeViaHost(
                    dylib: url,
                    tool: tool,
                    argumentsJSON: argumentsJSON,
                    timeoutSeconds: timeoutSeconds
                )
            } catch PluginDylibHost.HostError.hostNotFound {
                throw SandboxError.dylibHostMissing(url.path)
            }
        }
    }

    public static func runCLI(
        executable: URL,
        arguments: [String] = [],
        stdin: String? = nil,
        timeoutSeconds: TimeInterval = 15
    ) throws -> PluginSandboxResult {
        guard FileManager.default.isExecutableFile(atPath: executable.path) else {
            throw SandboxError.notExecutable(executable.path)
        }
        guard arguments.allSatisfy(isSafeArgument) else {
            throw SandboxError.invalidArguments
        }

        let sandbox = FileManager.default.temporaryDirectory
            .appendingPathComponent("grizzyclaw-plugin-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: sandbox, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: sandbox) }

        let proc = Process()
        proc.executableURL = executable
        proc.arguments = arguments
        proc.currentDirectoryURL = sandbox
        proc.environment = [
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
            "HOME": sandbox.path,
            "TMPDIR": sandbox.path,
        ]
        let outPipe = Pipe()
        let errPipe = Pipe()
        let inPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe
        proc.standardInput = inPipe

        try proc.run()
        if let stdin, let data = stdin.data(using: .utf8) {
            try inPipe.fileHandleForWriting.write(contentsOf: data)
        }
        try inPipe.fileHandleForWriting.close()

        let deadline = Date().addingTimeInterval(timeoutSeconds)
        while proc.isRunning, Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
        if proc.isRunning {
            proc.terminate()
            Thread.sleep(forTimeInterval: 0.2)
            if proc.isRunning { kill(proc.processIdentifier, SIGKILL) }
            throw SandboxError.timeout
        }

        let stdout = String(data: outPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        let stderr = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        return PluginSandboxResult(exitCode: proc.terminationStatus, stdout: stdout, stderr: stderr)
    }

    public static func sanitizePluginId(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._-"))
        var out = String(trimmed.unicodeScalars.map { allowed.contains($0) ? Character($0) : "-" })
        while out.contains("..") {
            out = out.replacingOccurrences(of: "..", with: ".")
        }
        while out.hasPrefix(".") { out = String(out.dropFirst()) }
        return out
    }

    public static func isSafeArgument(_ arg: String) -> Bool {
        let banned = CharacterSet(charactersIn: ";|&$`\n\r")
        return arg.rangeOfCharacter(from: banned) == nil
    }
}
