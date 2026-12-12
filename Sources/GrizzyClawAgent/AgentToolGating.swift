import Foundation
import GrizzyClawCore

/// Tool enablement and discovery for shared agent turns (implemented by ``GuiChatPrefsStore`` in UI).
@MainActor
public protocol AgentToolGating: AnyObject {
    func isToolOn(server: String, tool: String) -> Bool
    func resolvedMcpToolPair(modelMcp: String, modelTool: String) -> (String, String)
    var lastDiscovery: MCPToolsDiscoveryResult? { get }
    func applyDiscovery(_ discovery: MCPToolsDiscoveryResult)
}

/// Per-chat-session tool approval memory (always-allow pairs).
public final class ToolApprovalSessionState: @unchecked Sendable {
    public var alwaysAllowedPairs: Set<String> = []
    public init() {}

    /// Forgets every "Always allow" choice (called when a chat is cleared or a new chat starts).
    public func reset() { alwaysAllowedPairs.removeAll() }
}

public struct AgentTurnOptions {
    public var maxToolRounds: Int
    public var extraSystemPromptSuffix: String?
    public var toolGating: AgentToolGating?
    /// When true (default), OpenAI / Anthropic providers receive native `tools` payloads.
    public var useNativeFunctionCalling: Bool
    /// Skip approval UI for read-only mac-shell commands when config allows.
    public var execSafeCommandsSkipApproval: Bool
    /// Mutable always-allow pairs for this chat session.
    public var approvalSessionState: ToolApprovalSessionState?
    /// Called on the main actor before executing a gated tool; nil = auto-deny gated tools.
    public var toolApprovalHandler: (@MainActor (ToolApprovalRequest) async -> ToolApprovalDecision)?
    /// Provider load/download status (e.g. MLX weight progress).
    public var onProviderStatus: (@Sendable (String) -> Void)?
    /// When false, `runTurn` ignores prior persisted turns (scheduled/cron jobs start clean).
    public var reusePersistedSession: Bool

    public init(
        maxToolRounds: Int = 12,
        extraSystemPromptSuffix: String? = nil,
        toolGating: AgentToolGating? = nil,
        useNativeFunctionCalling: Bool = true,
        execSafeCommandsSkipApproval: Bool = true,
        approvalSessionState: ToolApprovalSessionState? = nil,
        toolApprovalHandler: (@MainActor (ToolApprovalRequest) async -> ToolApprovalDecision)? = nil,
        onProviderStatus: (@Sendable (String) -> Void)? = nil,
        reusePersistedSession: Bool = true
    ) {
        self.maxToolRounds = maxToolRounds
        self.extraSystemPromptSuffix = extraSystemPromptSuffix
        self.toolGating = toolGating
        self.useNativeFunctionCalling = useNativeFunctionCalling
        self.execSafeCommandsSkipApproval = execSafeCommandsSkipApproval
        self.approvalSessionState = approvalSessionState
        self.toolApprovalHandler = toolApprovalHandler
        self.onProviderStatus = onProviderStatus
        self.reusePersistedSession = reusePersistedSession
    }
}

public enum NativeToolNaming {
    public static let separator = "__"

    public static func composite(server: String, tool: String) -> String {
        "\(server)\(separator)\(tool)"
    }

    public static func split(_ composite: String) -> (server: String, tool: String) {
        guard let range = composite.range(of: separator) else {
            return (composite, "")
        }
        let server = String(composite[..<range.lowerBound])
        let tool = String(composite[range.upperBound...])
        return (server, tool)
    }
}

public enum ProviderNativeTools {
    public static func supports(_ resolved: ResolvedLLMStreamRequest) -> Bool {
        switch resolved {
        case .openAICompatible:
            // Ollama `/v1/chat/completions` accepts OpenAI-style `tools` (native function calling).
            return true
        case .anthropic, .bedrockConverse:
            return true
        case .mlx:
            return true
        case .lmStudioV1:
            // Native `/api/v1/chat` has no OpenAI `tools` key (MCP goes via `integrations`).
            // Prompt-based tool calling still runs in the agent loop.
            return false
        }
    }

    public static func openAITools(from discovery: MCPToolsDiscoveryResult, toolEnabled: (String, String) -> Bool) -> [[String: Any]] {
        ProviderToolSchemaBuilder.openAITools(from: discovery, toolEnabled: toolEnabled)
    }

    public static func anthropicTools(from discovery: MCPToolsDiscoveryResult, toolEnabled: (String, String) -> Bool) -> [[String: Any]] {
        ProviderToolSchemaBuilder.anthropicTools(from: discovery, toolEnabled: toolEnabled)
    }
}

public enum ProviderToolSchemaBuilder {
    public static func openAITools(
        from discovery: MCPToolsDiscoveryResult,
        toolEnabled: (String, String) -> Bool
    ) -> [[String: Any]] {
        var out: [[String: Any]] = []
        for (server, tools) in discovery.servers.sorted(by: { $0.key < $1.key }) {
            for tool in tools.sorted(by: { $0.name < $1.name }) {
                guard toolEnabled(server, tool.name) else { continue }
                let name = NativeToolNaming.composite(server: server, tool: tool.name)
                var fn: [String: Any] = [
                    "name": name,
                    "description": tool.description.isEmpty ? "MCP tool \(server).\(tool.name)" : tool.description,
                ]
                fn["parameters"] = parametersObject(from: tool.inputSchema)
                out.append(["type": "function", "function": fn])
            }
        }
        return out
    }

    public static func anthropicTools(
        from discovery: MCPToolsDiscoveryResult,
        toolEnabled: (String, String) -> Bool
    ) -> [[String: Any]] {
        var out: [[String: Any]] = []
        for (server, tools) in discovery.servers.sorted(by: { $0.key < $1.key }) {
            for tool in tools.sorted(by: { $0.name < $1.name }) {
                guard toolEnabled(server, tool.name) else { continue }
                let name = NativeToolNaming.composite(server: server, tool: tool.name)
                out.append([
                    "name": name,
                    "description": tool.description.isEmpty ? "MCP tool \(server).\(tool.name)" : tool.description,
                    "input_schema": parametersObject(from: tool.inputSchema),
                ])
            }
        }
        return out
    }

    private static func parametersObject(from schema: JSONValue?) -> [String: Any] {
        guard let schema else {
            return ["type": "object", "properties": [:] as [String: Any]]
        }
        if let obj = try? schema.jsonSerializationValue() as? [String: Any] {
            return obj
        }
        return ["type": "object", "properties": [:] as [String: Any]]
    }
}

public enum ToolApprovalRisk: String, Sendable {
    case low
    case high
}

public struct ToolApprovalRequest: Identifiable {
    public let id: UUID
    public let server: String
    public let tool: String
    public let argumentsSummaryJSON: String
    public let summary: String
    public let risk: ToolApprovalRisk

    public init(
        id: UUID = UUID(),
        server: String,
        tool: String,
        arguments: [String: Any],
        summary: String,
        risk: ToolApprovalRisk
    ) {
        self.id = id
        self.server = server
        self.tool = tool
        if let data = try? JSONSerialization.data(withJSONObject: arguments, options: [.sortedKeys]),
           let s = String(data: data, encoding: .utf8)
        {
            self.argumentsSummaryJSON = s
        } else {
            self.argumentsSummaryJSON = "{}"
        }
        self.summary = summary
        self.risk = risk
    }

    public var pairKey: String { "\(server)|\(tool)" }
}

public enum ToolApprovalDecision: Sendable {
    case approve
    case deny(reason: String?)
    case alwaysAllow
}

public enum ToolApprovalPolicy {
    private static let safeShellCommands: Set<String> = [
        "ls", "df", "pwd", "whoami", "date", "echo", "which", "uname", "id", "hostname",
    ]

    public static func requiresApproval(
        server: String,
        tool: String,
        arguments: [String: Any],
        skipSafeCommands: Bool,
        alwaysAllowedPairs: Set<String>
    ) -> Bool {
        let key = "\(server)|\(tool)"
        if alwaysAllowedPairs.contains(key) { return false }
        let srv = server.lowercased()
        let t = tool.lowercased()
        if srv == "mac-shell", t == "execute_command" {
            if skipSafeCommands, isSafeShellInvocation(arguments) { return false }
            return true
        }
        if srv == "grizzyclaw", t == "config" {
            let action = ((arguments["action"] as? String) ?? "").lowercased()
            return action == "apply"
        }
        if srv == "grizzyclaw", ["add_mcp_server", "update_mcp_server", "remove_mcp_server", "create_watcher", "update_watcher", "delete_watcher", "create_workspace", "update_workspace"].contains(t) {
            return true
        }
        if srv == "grizzyclaw", t == "shell_exec" {
            let cmd = (arguments["command"] as? String) ?? ""
            if skipSafeCommands, BuiltinShellService.isSafeReadOnly(cmd) { return false }
            return true
        }
        if srv == "grizzyclaw", ["write_file", "edit_file", "delete_file", "move_file", "file_write", "file_edit"].contains(t) {
            return true
        }
        if srv == "grizzyclaw", GoogleToolDescriptors.writeToolNames.contains(t) { return true }
        if srv == "grizzyclaw", t == "spawn_subagent" {
            return OrchestratorConfigurationStore.load().spawnPermission == .ask
        }
        return false
    }

    public static func risk(server: String, tool: String) -> ToolApprovalRisk {
        if server.lowercased() == "mac-shell", tool.lowercased() == "execute_command" {
            return .high
        }
        if server.lowercased() == "grizzyclaw",
           ["config", "add_mcp_server", "update_mcp_server", "shell_exec"].contains(tool.lowercased()) {
            return .high
        }
        return .low
    }

    public static func summary(server: String, tool: String, arguments: [String: Any]) -> String {
        if server.lowercased() == "mac-shell", tool.lowercased() == "execute_command" {
            let cmd = (arguments["command"] as? String) ?? "?"
            let args = (arguments["args"] as? [Any])?.map { String(describing: $0) }.joined(separator: " ") ?? ""
            return "Run shell command: \(cmd) \(args)".trimmingCharacters(in: .whitespaces)
        }
        if server.lowercased() == "grizzyclaw", tool.lowercased() == "config" {
            let action = (arguments["action"] as? String) ?? "apply"
            let yaml = (arguments["yaml"] as? String) ?? ""
            let preview = String(yaml.prefix(280))
            return preview.isEmpty ? "Apply GrizzyClaw config (\(action))" : "Apply GrizzyClaw config (\(action)):\n\(preview)"
        }
        if server.lowercased() == "grizzyclaw", tool.lowercased() == "shell_exec" {
            return "Run shell command: \(String(((arguments["command"] as? String) ?? "?").prefix(300)))"
        }
        if server.lowercased() == "grizzyclaw", tool.lowercased() == "spawn_subagent" {
            let prompt = (arguments["prompt"] as? String) ?? ""
            let target = (arguments["target_workspace"] as? String) ?? ""
            let prefix = target.isEmpty ? "Spawn sub-agent" : "Spawn sub-agent → \(target)"
            return "\(prefix): \(String(prompt.prefix(160)))"
        }
        if let data = try? JSONSerialization.data(withJSONObject: arguments, options: [.sortedKeys]),
           let s = String(data: data, encoding: .utf8)
        {
            return "\(server).\(tool): \(s)"
        }
        return "\(server).\(tool)"
    }

    private static func isSafeShellInvocation(_ arguments: [String: Any]) -> Bool {
        let command = ((arguments["command"] as? String) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        return safeShellCommands.contains(command)
    }
}
