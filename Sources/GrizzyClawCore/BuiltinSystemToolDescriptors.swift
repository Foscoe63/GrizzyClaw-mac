import Foundation

/// Built-in filesystem + shell tools that can be switched on or off per agent (workspace).
/// Workspace config keys: `builtin_filesystem_enabled` (default true), `builtin_shell_enabled` (default false).
public enum BuiltinSystemTools {
    public static let filesystemKey = "builtin_filesystem_enabled"
    public static let shellKey = "builtin_shell_enabled"

    public static let filesystemToolNames: Set<String> = [
        "read_file", "write_file", "edit_file", "list_directory", "list_allowed_directories",
        "create_directory", "delete_file", "file_read", "file_write", "file_edit", "dir_list",
        "search_files", "move_file", "file_info",
    ]
    public static let shellToolNames: Set<String> = ["shell_exec"]

    /// Resolve the flags for a workspace config (`nil` → defaults).
    public static func flags(from config: JSONValue?) -> (filesystem: Bool, shell: Bool) {
        (config?.bool(forKey: filesystemKey) ?? true, config?.bool(forKey: shellKey) ?? false)
    }

    public static func isAllowed(tool: String, config: JSONValue?) -> Bool {
        let f = flags(from: config)
        if shellToolNames.contains(tool) { return f.shell }
        if filesystemToolNames.contains(tool) { return f.filesystem }
        return true
    }

    private static func p(_ type: String, _ d: String) -> JSONValue {
        .object(["type": .string(type), "description": .string(d)])
    }

    private static func schema(_ props: [String: JSONValue], required: [String] = []) -> JSONValue {
        .object(["type": .string("object"), "properties": .object(props),
                 "required": .array(required.map { .string($0) })])
    }

    public static let tools: [MCPToolsDiscoveryResult.InternalTool] = [
        .init(server: "grizzyclaw", name: "shell_exec",
              description: "Run a shell command (zsh -c) inside Allowed Directories with a timeout and output cap. Asks the user for approval unless it is a single read-only command. sudo and destructive patterns are blocked.",
              inputSchema: schema([
                "command": p("string", "Command line to run."),
                "cwd": p("string", "Working directory inside Allowed Directories (default: first allowed directory)."),
                "timeout_seconds": p("integer", "1-300, default 30."),
              ], required: ["command"])),
        .init(server: "grizzyclaw", name: "search_files",
              description: "Find files under Allowed Directories by filename (`name`) and/or text inside files (`contains`). Returns paths (and first matching line).",
              inputSchema: schema([
                "root": p("string", "Folder to search (default: first allowed directory)."),
                "name": p("string", "Filename substring."), "contains": p("string", "Text to find inside files."),
                "limit": p("integer", "Max results, default 50."),
              ])),
        .init(server: "grizzyclaw", name: "move_file",
              description: "Move or rename a file/folder within Allowed Directories.",
              inputSchema: schema([
                "from": p("string", "Source path."), "to": p("string", "Destination path."),
                "overwrite": p("boolean", "Replace destination if it exists."),
              ], required: ["from", "to"])),
        .init(server: "grizzyclaw", name: "file_info",
              description: "Size, type and modified time of a path within Allowed Directories.",
              inputSchema: schema(["path": p("string", "Path.")], required: ["path"])),
    ]
}

extension MCPToolsDiscoveryResult {
    /// Hide built-in filesystem/shell tools the workspace has not enabled.
    public func filteredByBuiltinToolFlags(workspaceConfig: JSONValue?) -> MCPToolsDiscoveryResult {
        guard var tools = servers["grizzyclaw"] else { return self }
        tools = tools.filter { BuiltinSystemTools.isAllowed(tool: $0.name, config: workspaceConfig) }
        var by = servers
        by["grizzyclaw"] = tools
        return MCPToolsDiscoveryResult(servers: by, errorMessage: errorMessage)
    }
}
