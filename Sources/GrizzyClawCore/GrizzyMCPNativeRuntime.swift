import Foundation
import MCP
import System

// MARK: - Errors

public enum GrizzyMCPNativeError: LocalizedError {
    case serverNotFound(String)
    case serverDisabled(String)
    case notConnected(String)
    case invalidURL(String)
    case localExecutableInvalid(String)
    case localSpawnFailed(String)
    case timeout
    case toolExecutionFailed(String)
    case unsupportedArgumentType(String)

    public var errorDescription: String? {
        switch self {
        case .serverNotFound(let n): return "MCP server not in config: \(n)"
        case .serverDisabled(let n): return "MCP server disabled: \(n)"
        case .notConnected(let n): return "Not connected to MCP server: \(n)"
        case .invalidURL(let u): return "Invalid MCP URL: \(u)"
        case .localExecutableInvalid(let m): return m
        case .localSpawnFailed(let m): return m
        case .timeout: return "MCP request timed out"
        case .toolExecutionFailed(let m): return m
        case .unsupportedArgumentType(let m): return "Unsupported MCP argument type: \(m)"
        }
    }
}

/// Native MCP client (HTTP + stdio) using the official [swift-sdk](https://github.com/modelcontextprotocol/swift-sdk), aligned with Osaurus `MCPProviderManager`.
@MainActor
public final class GrizzyMCPNativeRuntime: ObservableObject {
    public static let shared = GrizzyMCPNativeRuntime()

    #if !os(iOS)
        private struct LocalSession {
            let process: Process
            let stdinPipe: Pipe
            let stdoutPipe: Pipe
        }
        private var localSessions: [String: LocalSession] = [:]
    #endif

    private var clients: [String: Client] = [:]

    private init() {}

    private static let clientName = "GrizzyClaw"
    private static let clientVersion =
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"

    // MARK: - Discovery (list tools for all enabled servers)

    /// Runs off the main actor so probing many MCP servers does not beach-ball the UI.
    public nonisolated static func discoverTools(servers: [MCPServerRow]) async throws -> MCPToolsDiscoveryResult {
        let enabled = servers.filter(\.enabled)
        var serversMap: [String: [MCPToolDescriptor]] = [:]
        var errs: [String] = []

        await withTaskGroup(of: (String, Result<[MCPToolDescriptor], Error>).self) { group in
            for row in enabled {
                group.addTask {
                    do {
                        let pairs = try await Self.discoverToolsForRow(row)
                        return (row.name, .success(pairs))
                    } catch {
                        return (row.name, .failure(error))
                    }
                }
            }
            for await (name, result) in group {
                switch result {
                case .success(let pairs):
                    serversMap[name] = pairs
                case .failure(let error):
                    GrizzyClawLog.error("MCP discovery [\(name)]: \(error.localizedDescription)")
                    errs.append("\(name): \(error.localizedDescription)")
                }
            }
        }

        // Normalize discovery keys: some models (and sometimes copy/pasted docs) append `[id=…]` to server names.
        // Keeping that suffix in the discovery map causes tool validation mismatches (e.g. tool call uses `ddg-search`
        // but discovery key is `ddg-search[id=ABC123]`). Strip bracket suffixes to make discovery consistent.
        if !serversMap.isEmpty {
            let knownServerNames = servers.map(\.name)
            var normalized: [String: [MCPToolDescriptor]] = [:]
            for (srv, tools) in serversMap {
                let canon = MCPIdentityResolution.canonicalServerName(
                    modelOutput: srv, knownServers: knownServerNames)
                if normalized[canon] == nil {
                    normalized[canon] = tools
                } else {
                    // Collision is unlikely; if it happens, keep stable order and de-dupe by tool name.
                    var merged = normalized[canon] ?? []
                    let existing = Set(merged.map(\.name))
                    for t in tools where !existing.contains(t.name) {
                        merged.append(t)
                    }
                    normalized[canon] = merged
                }
            }
            serversMap = normalized
        }

        let errMsg: String?
        if errs.isEmpty {
            errMsg = nil
        } else {
            errMsg = errs.joined(separator: "\n")
        }
        return MCPToolsDiscoveryResult(servers: serversMap, errorMessage: errMsg)
    }

    private nonisolated static func discoverToolsForRow(_ row: MCPServerRow) async throws
        -> [MCPToolDescriptor]
    {
        let discT = discoveryTimeout(from: row)
        let tools: [Tool]
        if row.dictionary["url"] != nil {
            #if os(iOS)
                guard row.usesHTTPOrHTTPSMCPURL else {
                    throw GrizzyMCPNativeError.invalidURL(
                        "On iPad, MCP server URLs must use http:// or https://.")
                }
            #endif
            let client = try await connectRemoteDiscoveryClient(row: row)
            defer { Task { await client.disconnect() } }
            tools = try await GrizzyAsyncTimeout.run(
                seconds: discT, timeoutError: GrizzyMCPNativeError.timeout
            ) {
                try await listAllTools(client: client)
            }
        } else {
            #if os(iOS)
                throw GrizzyMCPNativeError.localExecutableInvalid(
                    "Local MCP servers are not supported on iOS.")
            #else
                tools = try await discoverLocalTools(row: row, timeout: discT)
            #endif
        }
        return tools.map { t in
            MCPToolDescriptor(
                name: t.name,
                description: String((t.description ?? "").prefix(400)),
                inputSchema: mcpSchemaJSONValue(t.inputSchema)
            )
        }
    }

    private nonisolated static func mcpSchemaJSONValue(_ schema: Value) -> JSONValue? {
        do {
            let data = try JSONEncoder().encode(schema)
            return try JSONDecoder().decode(JSONValue.self, from: data)
        } catch {
            GrizzyClawLog.error("MCP schema conversion failed: \(error.localizedDescription)")
            return nil
        }
    }

    private static func listAllTools(client: Client) async throws -> [Tool] {
        var all: [Tool] = []
        var cursor: String?
        repeat {
            let (tools, next) = try await client.listTools(cursor: cursor)
            all.append(contentsOf: tools)
            cursor = next
        } while cursor != nil
        return all
    }

    private nonisolated static func connectRemoteDiscoveryClient(row: MCPServerRow) async throws
        -> Client
    {
        guard let urlStr = row.dictionary["url"] as? String,
            let endpoint = URL(string: urlStr.trimmingCharacters(in: .whitespacesAndNewlines))
        else {
            throw GrizzyMCPNativeError.invalidURL((row.dictionary["url"] as? String) ?? "")
        }
        let disc = discoveryTimeout(from: row)
        let configuration = URLSessionConfiguration.default
        let headers = Self.stringHeaders(from: row.dictionary["headers"])
        if !headers.isEmpty {
            configuration.httpAdditionalHeaders = headers
        }
        configuration.timeoutIntervalForRequest = disc
        configuration.timeoutIntervalForResource = disc
        let transport = HTTPClientTransport(
            endpoint: endpoint,
            configuration: configuration,
            streaming: false
        )
        let client = Client(name: "GrizzyClaw", version: "1.0.0")
        _ = try await GrizzyAsyncTimeout.run(
            seconds: disc, timeoutError: GrizzyMCPNativeError.timeout
        ) {
            try await client.connect(transport: transport)
        }
        return client
    }

    private nonisolated static func discoverLocalTools(row: MCPServerRow, timeout: TimeInterval)
        async throws -> [Tool]
    {
        #if os(iOS)
            _ = row
            _ = timeout
            throw GrizzyMCPNativeError.localExecutableInvalid(
                "Local MCP servers are not supported on iOS.")
        #else
            guard let cmd = row.dictionary["command"] as? String,
                !cmd.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else {
                throw GrizzyMCPNativeError.localExecutableInvalid(
                    "No command for local MCP server \(row.name)")
            }
            guard let resolved = MCPLocalMCPProcessController.resolveExecutable(cmd) else {
                throw GrizzyMCPNativeError.localExecutableInvalid("Command not found: \(cmd)")
            }
            var args = MCPServerRuntimeStatus.normalizeMCPArgs(row.dictionary["args"])
            if row.name.lowercased().contains("filesystem") || cmd.lowercased().contains("filesystem") {
                args = MCPServerRuntimeStatus.mergeAllowPathsIntoArgs(
                    args: args,
                    allowedDirectories: AllowedDirectoriesPolicy.effectiveDirectories()
                )
            }
            let stdinPipe = Pipe()
            let stdoutPipe = Pipe()
            let process = Process()
            process.executableURL = URL(fileURLWithPath: resolved)
            process.arguments = args
            if let env = row.dictionary["env"] as? [String: Any] {
                process.environment = MCPLocalMCPProcessController.expandedEnvironmentForMCP(
                    merging: env)
            } else {
                process.environment = MCPLocalMCPProcessController.expandedEnvironmentForMCP(
                    merging: nil)
            }
            process.standardInput = stdinPipe
            process.standardOutput = stdoutPipe
            process.standardError = FileHandle.nullDevice
            do {
                try process.run()
            } catch {
                throw GrizzyMCPNativeError.localSpawnFailed(error.localizedDescription)
            }
            let readFd = FileDescriptor(rawValue: stdoutPipe.fileHandleForReading.fileDescriptor)
            let writeFd = FileDescriptor(rawValue: stdinPipe.fileHandleForWriting.fileDescriptor)
            let transport = StdioTransport(input: readFd, output: writeFd)
            let client = Client(name: "GrizzyClaw", version: "1.0.0")
            defer {
                Task { await client.disconnect() }
                Self.terminateProcessWithoutBlocking(process)
            }
            _ = try await GrizzyAsyncTimeout.run(
                seconds: timeout, timeoutError: GrizzyMCPNativeError.timeout
            ) {
                try await client.connect(transport: transport)
            }
            return try await GrizzyAsyncTimeout.run(
                seconds: timeout, timeoutError: GrizzyMCPNativeError.timeout
            ) {
                try await listAllTools(client: client)
            }
        #endif
    }

    public func discoverTools(servers: [MCPServerRow]) async throws -> MCPToolsDiscoveryResult {
        try await Self.discoverTools(servers: servers)
    }

    // MARK: - Tool call

    public func callTool(
        mcpServersFile: String,
        server: String,
        tool: String,
        arguments: [String: Any]
    ) async throws -> String {
        let expanded =
            (mcpServersFile.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "~/.grizzyclaw/grizzyclaw.json" : mcpServersFile) as NSString
        let path = expanded.expandingTildeInPath
        let url = URL(fileURLWithPath: path)
        let rows = try MCPServersFileIO.load(url: url)
        let knownServers = rows.map(\.name)
        let canonicalRequestedServer = MCPIdentityResolution.canonicalServerName(
            modelOutput: server,
            knownServers: knownServers
        )
        guard
            let row = rows.first(where: {
                MCPIdentityResolution.canonicalServerName(
                    modelOutput: $0.name, knownServers: knownServers)
                    == canonicalRequestedServer
            })
        else {
            throw GrizzyMCPNativeError.serverNotFound(canonicalRequestedServer)
        }
        guard row.enabled else {
            throw GrizzyMCPNativeError.serverDisabled(canonicalRequestedServer)
        }
        #if os(iOS)
            guard row.usesHTTPOrHTTPSMCPURL else {
                throw GrizzyMCPNativeError.localExecutableInvalid(
                    "On iPad, only MCP servers with http:// or https:// URLs can run. Remove stdio/command servers from this file or use them on Mac."
                )
            }
        #endif

        if clients[row.name] == nil {
            _ = try await connectClient(for: row)
        }
        guard let client = clients[row.name] else {
            throw GrizzyMCPNativeError.notConnected(canonicalRequestedServer)
        }

        let args = try GrizzyMCPValueConversion.mcpValues(from: arguments)
        let toolTimeout = toolCallTimeout(from: row)

        let (content, isError) = try await Self.callMCPTool(
            client: client,
            toolName: tool,
            arguments: args,
            timeout: toolTimeout
        )
        if let isError, isError {
            let errorText = GrizzyMCPValueConversion.string(from: content)
            throw GrizzyMCPNativeError.toolExecutionFailed(
                errorText.isEmpty ? "Tool returned error" : errorText)
        }
        return GrizzyMCPValueConversion.string(from: content)
    }

    private nonisolated static func callMCPTool(
        client: Client,
        toolName: String,
        arguments: [String: Value],
        timeout: TimeInterval
    ) async throws -> ([Tool.Content], Bool?) {
        try await GrizzyAsyncTimeout.run(
            seconds: timeout, timeoutError: GrizzyMCPNativeError.timeout
        ) {
            try await client.callTool(name: toolName, arguments: arguments)
        }
    }

    // MARK: - Validate (add / edit sheet)

    public func testRemote(urlString: String, headers: [String: String]) async throws -> Int {
        try await Self.testRemote(urlString: urlString, headers: headers)
    }

    public nonisolated static func testRemote(urlString: String, headers: [String: String]) async throws -> Int {
        guard let endpoint = URL(string: urlString.trimmingCharacters(in: .whitespacesAndNewlines))
        else {
            throw GrizzyMCPNativeError.invalidURL(urlString)
        }
        let configuration = URLSessionConfiguration.default
        if !headers.isEmpty {
            configuration.httpAdditionalHeaders = headers
        }
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 25
        let transport = HTTPClientTransport(
            endpoint: endpoint,
            configuration: configuration,
            streaming: false
        )
        let client = await Client(name: Self.clientName, version: Self.clientVersion)
        _ = try await client.connect(transport: transport)
        let n = try await Self.listAllTools(client: client).count
        await client.disconnect()
        return n
    }

    public func testLocal(
        command: String,
        args: [String],
        env: [String: String]
    ) async throws -> Int {
        try await Self.testLocal(command: command, args: args, env: env)
    }

    public nonisolated static func testLocal(
        command: String,
        args: [String],
        env: [String: String]
    ) async throws -> Int {
        #if os(iOS)
            throw GrizzyMCPNativeError.localExecutableInvalid(
                "Local MCP servers are not supported on iOS.")
        #else
            let exe = command.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let resolved = MCPLocalMCPProcessController.resolveExecutable(exe) else {
                throw GrizzyMCPNativeError.localExecutableInvalid("Command not found: \(exe)")
            }
            let stdinPipe = Pipe()
            let stdoutPipe = Pipe()
            let process = Process()
            process.executableURL = URL(fileURLWithPath: resolved)
            process.arguments = args
            let merged = MCPLocalMCPProcessController.expandedEnvironmentForMCP(merging: env)
            process.environment = merged
            process.standardInput = stdinPipe
            process.standardOutput = stdoutPipe
            process.standardError = FileHandle.nullDevice
            do {
                try process.run()
            } catch {
                throw GrizzyMCPNativeError.localSpawnFailed(error.localizedDescription)
            }
            let readHandle = stdoutPipe.fileHandleForReading
            let writeHandle = stdinPipe.fileHandleForWriting
            let readFd = FileDescriptor(rawValue: readHandle.fileDescriptor)
            let writeFd = FileDescriptor(rawValue: writeHandle.fileDescriptor)
            let transport = StdioTransport(input: readFd, output: writeFd)
            let client = await Client(name: Self.clientName, version: Self.clientVersion)
            do {
                _ = try await client.connect(transport: transport)
                let n = try await GrizzyAsyncTimeout.run(
                    seconds: 25, timeoutError: GrizzyMCPNativeError.timeout
                ) {
                    try await Self.listAllTools(client: client)
                }.count
                await client.disconnect()
                Self.terminateProcessWithoutBlocking(process)
                return n
            } catch {
                await client.disconnect()
                Self.terminateProcessWithoutBlocking(process)
                throw error
            }
        #endif
    }

    // MARK: - Connect / disconnect

    private func connectClient(for row: MCPServerRow) async throws -> Client {
        if let existing = clients[row.name] {
            return existing
        }
        if row.dictionary["url"] != nil {
            #if os(iOS)
                guard row.usesHTTPOrHTTPSMCPURL else {
                    throw GrizzyMCPNativeError.invalidURL(
                        "On iPad, MCP server URLs must use http:// or https://.")
                }
            #endif
            return try await connectRemote(row: row)
        }
        #if os(iOS)
            throw GrizzyMCPNativeError.localExecutableInvalid(
                "Local MCP servers are not supported on iOS.")
        #else
            return try await connectLocal(row: row)
        #endif
    }

    private func connectRemote(row: MCPServerRow) async throws -> Client {
        guard let urlStr = row.dictionary["url"] as? String,
            let endpoint = URL(string: urlStr.trimmingCharacters(in: .whitespacesAndNewlines))
        else {
            throw GrizzyMCPNativeError.invalidURL((row.dictionary["url"] as? String) ?? "")
        }
        let disc = Self.discoveryTimeout(from: row)
        let toolT = toolCallTimeout(from: row)
        let configuration = URLSessionConfiguration.default
        let headers = Self.stringHeaders(from: row.dictionary["headers"])
        if !headers.isEmpty {
            configuration.httpAdditionalHeaders = headers
        }
        configuration.timeoutIntervalForRequest = disc
        configuration.timeoutIntervalForResource = max(disc, toolT)
        let transport = HTTPClientTransport(
            endpoint: endpoint,
            configuration: configuration,
            streaming: false
        )
        let client = Client(name: Self.clientName, version: Self.clientVersion)
        _ = try await client.connect(transport: transport)
        clients[row.name] = client
        return client
    }

    private func connectLocal(row: MCPServerRow) async throws -> Client {
        #if os(iOS)
            _ = row
            throw GrizzyMCPNativeError.localExecutableInvalid(
                "Local MCP servers are not supported on iOS.")
        #else
            let connected = try await Self.connectLocalClient(row: row)
            localSessions[row.name] = connected.session
            clients[row.name] = connected.client
            return connected.client
        #endif
    }

    #if !os(iOS)
        private struct ConnectedLocalClient {
            let client: Client
            let session: LocalSession
        }

        /// Spawns and handshakes a local stdio MCP process off the main actor (`process.run()` is synchronous).
        private nonisolated static func connectLocalClient(row: MCPServerRow) async throws -> ConnectedLocalClient {
            guard let cmd = row.dictionary["command"] as? String,
                !cmd.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else {
                throw GrizzyMCPNativeError.localExecutableInvalid(
                    "No command for local MCP server \(row.name)")
            }
            guard let resolved = MCPLocalMCPProcessController.resolveExecutable(cmd) else {
                throw GrizzyMCPNativeError.localExecutableInvalid("Command not found: \(cmd)")
            }
            var args = MCPServerRuntimeStatus.normalizeMCPArgs(row.dictionary["args"])
            if row.name.lowercased().contains("filesystem") || cmd.lowercased().contains("filesystem") {
                args = MCPServerRuntimeStatus.mergeAllowPathsIntoArgs(
                    args: args,
                    allowedDirectories: AllowedDirectoriesPolicy.effectiveDirectories()
                )
            }
            let stdinPipe = Pipe()
            let stdoutPipe = Pipe()
            let process = Process()
            process.executableURL = URL(fileURLWithPath: resolved)
            process.arguments = args
            if let env = row.dictionary["env"] as? [String: Any] {
                process.environment = MCPLocalMCPProcessController.expandedEnvironmentForMCP(
                    merging: env)
            } else {
                process.environment = MCPLocalMCPProcessController.expandedEnvironmentForMCP(
                    merging: nil)
            }
            process.standardInput = stdinPipe
            process.standardOutput = stdoutPipe
            process.standardError = FileHandle.nullDevice
            do {
                try process.run()
            } catch {
                throw GrizzyMCPNativeError.localSpawnFailed(error.localizedDescription)
            }
            let session = LocalSession(
                process: process, stdinPipe: stdinPipe, stdoutPipe: stdoutPipe)
            let readFd = FileDescriptor(rawValue: stdoutPipe.fileHandleForReading.fileDescriptor)
            let writeFd = FileDescriptor(rawValue: stdinPipe.fileHandleForWriting.fileDescriptor)
            let transport = StdioTransport(input: readFd, output: writeFd)
            let client = await Client(name: Self.clientName, version: Self.clientVersion)
            do {
                _ = try await client.connect(transport: transport)
            } catch {
                Self.terminateProcessWithoutBlocking(process)
                throw error
            }
            return ConnectedLocalClient(client: client, session: session)
        }
    #endif

    private func cleanupFailedLocal(name: String) {
        #if os(iOS)
            clients.removeValue(forKey: name)
        #else
            clients.removeValue(forKey: name)
            if let session = localSessions.removeValue(forKey: name) {
                Self.terminateProcessWithoutBlocking(session.process)
            }
        #endif
    }

    public func disconnect(name: String) {
        Task {
            if let c = clients.removeValue(forKey: name) {
                await c.disconnect()
            }
            #if !os(iOS)
                if let session = localSessions.removeValue(forKey: name) {
                    Self.terminateProcessWithoutBlocking(session.process)
                }
            #endif
        }
    }

    public func disconnectAll() {
        let names = Array(clients.keys)
        for n in names {
            disconnect(name: n)
        }
    }

    private nonisolated static func terminateProcessWithoutBlocking(_ process: Process) {
        DispatchQueue.global(qos: .utility).async {
            if process.isRunning {
                process.terminate()
                let deadline = Date().addingTimeInterval(3)
                while process.isRunning && Date() < deadline {
                    Thread.sleep(forTimeInterval: 0.05)
                }
                if process.isRunning {
                    process.interrupt()
                    process.waitUntilExit()
                }
            }
        }
    }

    private nonisolated static func discoveryTimeout(from row: MCPServerRow) -> TimeInterval {
        if let t = row.dictionary["timeout_s"] as? Int, t > 0 {
            return TimeInterval(min(300, max(5, t)))
        }
        return 10
    }

    private func toolCallTimeout(from row: MCPServerRow) -> TimeInterval {
        Self.discoveryTimeout(from: row) + 20
    }

    private nonisolated static func stringHeaders(from any: Any?) -> [String: String] {
        if let h = any as? [String: String] { return h }
        guard let h = any as? [String: Any] else { return [:] }
        var out: [String: String] = [:]
        for (k, v) in h {
            if let s = v as? String {
                out[k] = s
            } else if let n = v as? NSNumber {
                out[k] = n.stringValue
            } else {
                out[String(describing: k)] = String(describing: v)
            }
        }
        return out
    }

    private func withTimeout<T: Sendable>(
        seconds: TimeInterval, _ op: @escaping @Sendable () async throws -> T
    ) async throws -> T {
        try await GrizzyAsyncTimeout.run(
            seconds: seconds, timeoutError: GrizzyMCPNativeError.timeout, operation: op)
    }
}
