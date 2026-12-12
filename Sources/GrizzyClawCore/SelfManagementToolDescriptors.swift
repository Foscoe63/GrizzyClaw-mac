import Foundation

/// Model-facing descriptors for tools that let an agent manage its own app:
/// watchers, MCP servers and workspaces (scheduler and `config` live elsewhere).
public enum SelfManagementToolDescriptors {
    public static let toolNames: [String] = [
        "list_watchers", "create_watcher", "update_watcher", "delete_watcher",
        "list_mcp_servers", "add_mcp_server", "update_mcp_server", "remove_mcp_server",
        "set_mcp_server_enabled",
        "list_workspaces", "create_workspace", "update_workspace",
    ]

    private static func prop(_ type: String, _ description: String) -> JSONValue {
        .object(["type": .string(type), "description": .string(description)])
    }

    private static func schema(_ props: [String: JSONValue], required: [String] = []) -> JSONValue {
        .object([
            "type": .string("object"),
            "properties": .object(props),
            "required": .array(required.map { .string($0) }),
        ])
    }

    private static let watcherProps: [String: JSONValue] = [
        "name": prop("string", "Short label."),
        "instructions": prop("string", "What the agent should do when files change."),
        "watch_path": prop("string", "Folder to watch (must be inside Allowed Directories)."),
        "recursive": prop("boolean", "Watch subfolders. Default true."),
        "responsiveness": prop("string", "fast | balanced | patient."),
        "enabled": prop("boolean", "Whether the watcher runs."),
        "include_globs": .object(["type": .string("array"), "items": .object(["type": .string("string")])]),
        "exclude_globs": .object(["type": .string("array"), "items": .object(["type": .string("string")])]),
        "max_convergence": prop("integer", "Max agent passes per trigger."),
        "workspace_id": prop("string", "Workspace (agent) that runs the watcher."),
    ]

    private static let mcpProps: [String: JSONValue] = [
        "name": prop("string", "Server name (key in mcpServers)."),
        "url": prop("string", "http(s) MCP endpoint (remote server)."),
        "command": prop("string", "Executable for a local stdio server, e.g. npx."),
        "args": .object(["type": .string("array"), "items": .object(["type": .string("string")])]),
        "env": prop("object", "Environment variables for a local server. Do not put secrets in chat; ask the user to add keys in Preferences."),
        "headers": prop("object", "HTTP headers for a remote server."),
        "enabled": prop("boolean", "Whether the server is enabled."),
        "quick_add": prop("string", "Alternative: npm slug, pypi:pkg, URL or command line; name is derived."),
    ]

    private static let workspaceProps: [String: JSONValue] = [
        "name": prop("string", "Workspace display name."),
        "description": prop("string", "Short description."),
        "icon": prop("string", "Emoji icon."),
        "color": prop("string", "Hex color, e.g. #007AFF."),
        "system_prompt": prop("string", "System prompt stored in the workspace config."),
        "llm_provider": prop("string", "Provider id for this workspace."),
        "llm_model": prop("string", "Model id for this workspace."),
        "temperature": prop("number", "Sampling temperature."),
        "max_tokens": prop("integer", "Max completion tokens."),
    ]

    public static let tools: [MCPToolsDiscoveryResult.InternalTool] = [
        .init(server: "grizzyclaw", name: "list_watchers",
              description: "List folder watchers (~/.grizzyclaw/watchers).", inputSchema: schema([:])),
        .init(server: "grizzyclaw", name: "create_watcher",
              description: "Create a folder watcher that runs the agent when files change. Use this, not launchd/fswatch scripts.",
              inputSchema: schema(watcherProps, required: ["name", "instructions", "watch_path"])),
        .init(server: "grizzyclaw", name: "update_watcher",
              description: "Edit a watcher by `watcher_id`; only the provided fields change.",
              inputSchema: schema(watcherProps.merging(["watcher_id": prop("string", "Id from list_watchers.")]) { a, _ in a },
                                  required: ["watcher_id"])),
        .init(server: "grizzyclaw", name: "delete_watcher",
              description: "Delete a watcher by `watcher_id`.",
              inputSchema: schema(["watcher_id": prop("string", "Id from list_watchers.")], required: ["watcher_id"])),
        .init(server: "grizzyclaw", name: "list_mcp_servers",
              description: "List configured MCP servers with enabled state (env values and headers are masked).",
              inputSchema: schema([:])),
        .init(server: "grizzyclaw", name: "add_mcp_server",
              description: "Add an MCP server (remote `url` or local `command`+`args`, or `quick_add`). Requires user approval.",
              inputSchema: schema(mcpProps)),
        .init(server: "grizzyclaw", name: "update_mcp_server",
              description: "Change fields of an existing MCP server by `name`. Requires user approval.",
              inputSchema: schema(mcpProps, required: ["name"])),
        .init(server: "grizzyclaw", name: "remove_mcp_server",
              description: "Remove an MCP server by `name`. Requires user approval.",
              inputSchema: schema(["name": prop("string", "Server name.")], required: ["name"])),
        .init(server: "grizzyclaw", name: "set_mcp_server_enabled",
              description: "Enable or disable an MCP server by `name`.",
              inputSchema: schema(["name": prop("string", "Server name."), "enabled": prop("boolean", "New state.")],
                                  required: ["name", "enabled"])),
        .init(server: "grizzyclaw", name: "list_workspaces",
              description: "List workspaces (agents) with id, name and active flag.", inputSchema: schema([:])),
        .init(server: "grizzyclaw", name: "create_workspace",
              description: "Create a new workspace (agent).", inputSchema: schema(workspaceProps, required: ["name"])),
        .init(server: "grizzyclaw", name: "update_workspace",
              description: "Edit a workspace by `workspace_id`; only the provided fields change.",
              inputSchema: schema(workspaceProps.merging(["workspace_id": prop("string", "Id from list_workspaces.")]) { a, _ in a },
                                  required: ["workspace_id"])),
    ]
}
