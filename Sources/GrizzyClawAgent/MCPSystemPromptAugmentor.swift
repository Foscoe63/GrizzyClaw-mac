import Foundation
import GrizzyClawCore

/// Appends MCP tool instructions (Python `AgentCore` parity, compact) to the workspace system prompt.
public enum MCPSystemPromptAugmentor {
    /// When non-empty, append to system prompt so the model emits `TOOL_CALL = { "mcp", "tool", "arguments" }` like the Python app.
    public static func mcpSuffix(
        discovery: MCPToolsDiscoveryResult,
        toolEnabled: (String, String) -> Bool,
        nativeToolsEnabled: Bool = false
    ) -> String {
        if discovery.servers.isEmpty { return "" }

        var lines: [String] = []
        lines.append("## MCP tools (native Mac chat)")
        if nativeToolsEnabled {
            lines.append(
                "Call tools using the provider tool API (function names are `server__tool`). "
                    + "Use only enabled tools listed below. After tool results return, continue the answer; do not repeat the same call."
            )
        } else {
            lines.append(
                "Each line below is `server_id.tool_id`. In JSON, put **server_id** in \"mcp\" and **tool_id** in \"tool\" — they are different strings. "
                    + "Do not put the server_id (left of the dot) in \"tool\"; do not invent tool names from memory."
            )
            lines.append(
                "When you need external data or actions, output exactly: TOOL_CALL = { \"mcp\": \"server_name\", \"tool\": \"tool_name\", \"arguments\": { ... } } "
                    + "(plain text, no markdown fences around the JSON). "
                    + "Do not prepend commentary, routing, or `to=` lines — only that TOOL_CALL line (or the same JSON object alone). "
                    + "Use only server and tool names listed below that are enabled for this session (exact names, no extra brackets or ids). "
                    + "Fill \"arguments\" with what the tool needs (e.g. search query). "
                    + "After tool results appear in the next user message, continue the answer; do not repeat the same TOOL_CALL."
            )
            lines.append(
                "Before telling the user a tool is unavailable, scan the enabled tools listed below and issue a TOOL_CALL when a match exists."
            )
        }
        let schedulerEnabled = discovery.servers["grizzyclaw"]?
            .contains(where: { $0.name == "create_scheduled_task" }) == true
            && toolEnabled("grizzyclaw", "create_scheduled_task")
        if discovery.servers["grizzyclaw"]?.contains(where: { $0.name == "inspect" }) == true,
           toolEnabled("grizzyclaw", "inspect")
        {
            lines.append(
                "For GrizzyClaw itself (what's configured, workspaces, MCP, schedules, the Orchestrator): call `grizzyclaw.inspect` and `grizzyclaw.help` — never answer those from memory. Change allow-listed settings with `grizzyclaw.config` (plan then apply)."
            )
        }
        if schedulerEnabled {
            lines.append(
                "For reminders, recurring jobs, or anything that should run on a schedule: call `grizzyclaw.create_scheduled_task` (new), `grizzyclaw.update_scheduled_task` (edit existing), `grizzyclaw.delete_scheduled_task` (remove one), or `grizzyclaw.delete_all_scheduled_tasks` (clear all) with the task's `task_id` when deleting one. "
                    + "Tasks appear in the GrizzyClaw Scheduler window (~/.grizzyclaw/scheduled_tasks.json). "
                    + "Never reply with a2ui/Visual Canvas cards for scheduler work — only use these tools."
            )
            lines.append(
                "Cron uses the Mac's **local time zone** (not UTC). For daily 11:30 PM Eastern use `30 23 * * *` — do not convert to UTC offsets like `30 3` or `30 4`."
            )
            lines.append(
                "When the task should save output (e.g. a security report), put the full path in `message`, e.g. `Write results to ~/Documents/Security.md`."
            )
            lines.append(
                "Never create system crontab entries, launchd plists, `crontab -e`, or shell scripts to schedule work — use `grizzyclaw.create_scheduled_task` instead."
            )
            lines.append(
                "To delete scheduled tasks, call `grizzyclaw.delete_scheduled_task` with each `task_id`, or `grizzyclaw.delete_all_scheduled_tasks` to remove every task. Do not use `spawn_subagent` for deletes."
            )
        }
        func grizzyHas(_ names: [String]) -> Bool {
            names.contains { n in
                discovery.servers["grizzyclaw"]?.contains(where: { $0.name == n }) == true
                    && toolEnabled("grizzyclaw", n)
            }
        }
        if grizzyHas(["shell_exec"]) {
            lines.append(
                "For shell work prefer `grizzyclaw.shell_exec` (command, optional cwd inside Allowed Directories, timeout_seconds). It asks the user for approval; sudo is blocked. Check `exit_code` and `output` before claiming success."
            )
        }
        if grizzyHas(["read_file", "search_files", "write_file"]) {
            lines.append(
                "For files use `grizzyclaw.read_file`, `write_file`, `edit_file`, `list_directory`, `search_files`, `move_file`, `file_info` — only inside Allowed Directories. Verify writes with a follow-up read before saying a file was saved."
            )
        }
        if grizzyHas(["create_watcher", "update_watcher", "delete_watcher", "list_watchers"]) {
            lines.append(
                "To react to file changes in a folder, use `grizzyclaw.create_watcher` (name, instructions, watch_path inside Allowed Directories); manage with `list_watchers`, `update_watcher`, `delete_watcher`. Never use fswatch, launchd or shell loops."
            )
        }
        if grizzyHas(["add_mcp_server", "list_mcp_servers", "set_mcp_server_enabled"]) {
            lines.append(
                "To add or change MCP servers use `grizzyclaw.list_mcp_servers`, `add_mcp_server` (url, or command+args, or quick_add), `update_mcp_server`, `remove_mcp_server`, `set_mcp_server_enabled` — do not edit grizzyclaw.json by hand. Never put API keys in tool arguments or chat; tell the user to add them in Preferences."
            )
        }
        if grizzyHas(["create_workspace", "update_workspace", "list_workspaces"]) {
            lines.append(
                "To create or edit agents (workspaces) use `grizzyclaw.list_workspaces`, `create_workspace`, `update_workspace` (system_prompt, llm_provider, llm_model, temperature, max_tokens)."
            )
        }
        if grizzyHas(["gmail_search", "gmail_send", "calendar_list", "calendar_create"]) {
            lines.append(
                "For email and calendar use `grizzyclaw.gmail_search`/`gmail_read`/`gmail_send` and `calendar_list`/`calendar_create`/`calendar_delete`. Call `google_status` first if unsure it is connected; if not, tell the user to sign in under Preferences → Google. Calendar reads take a time window (`today`, `this week`, `2026-09-01..2026-09-30`), not search words. Sends and calendar changes ask the user for approval — only report success when the tool returns a message id or event link."
            )
        }
        if discovery.servers["grizzyclaw"]?.contains(where: { $0.name == "run_scheduled_task" }) == true,
           toolEnabled("grizzyclaw", "run_scheduled_task")
        {
            lines.append(
                "When the user asks to run a scheduled task: call `grizzyclaw.list_scheduled_tasks`, pick the matching `task_id`, then `grizzyclaw.run_scheduled_task` with that id (waits for completion by default). Do not manually re-run the task message via mac-shell unless run_scheduled_task fails."
            )
            lines.append(
                "To run a scheduled task immediately, call `grizzyclaw.run_scheduled_task` with `task_id`. "
                    + "It waits for completion by default and returns the run result; pass `\"wait\": false` only to fire-and-forget."
            )
        }
        if discovery.servers.keys.contains(where: { $0.lowercased() == "mac-shell" }),
           toolEnabled("mac-shell", "execute_command")
        {
            lines.append(
                "Shell scripts via mac-shell: use `mac-shell.execute_command` with `\"command\": \"bash\"` and `\"args\": [\"/full/path/to/script.sh\"]`. "
                    + "Do NOT whitelist script paths — whitelist the runner (`bash`) only. "
                    + "Never use `<tool_call>` XML tags; use TOOL_CALL = { ... } plain text only."
            )
        }
        if let macuse = macuseLowContextServer(in: discovery, toolEnabled: toolEnabled) {
            lines.append(
                "Macuse Low Context Mode: first call `\(macuse).get_tool_definitions` with arguments { \"names\": [\"*\"] } "
                    + "(or a glob like \"calendar_*\"). Then call `\(macuse).call_tool_by_name` with "
                    + "{ \"name\": \"<exact tool>\", \"arguments\": { ... } }. "
                    + "Never call get_tool_definitions with empty arguments — `names` is required."
            )
        }
        lines.append(
            "Do not invent server names like `mcp.events` or tool names like `events`; use only exact discovered names from the list below."
        )
        let allowedDirs = AllowedDirectoriesPolicy.effectiveDirectories()
        let allowedDirsFormatted = allowedDirs.map { "`\($0)`" }.joined(separator: ", ")

        if let fsServer = filesystemServer(in: discovery, toolEnabled: toolEnabled) {
            lines.append(
                "For file create/write/edit: use `\(fsServer).fast_write_file` (call `\(fsServer).fast_list_allowed_directories` first). "
                    + "Allowed directories: \(allowedDirsFormatted). "
                    + "Do not claim a file was saved until you receive a [Tool result …] block confirming the write."
            )
        } else if discovery.servers["grizzyclaw"]?.contains(where: { $0.name == "write_file" }) == true {
            lines.append(
                "For file operations: use `grizzyclaw.read_file`, `grizzyclaw.write_file`, `grizzyclaw.edit_file`, and `grizzyclaw.list_directory`. "
                    + "Allowed directories: \(allowedDirsFormatted)."
            )
        }
        if discovery.servers[GrizzyClawAirFirstPartyToolCatalog.airServerName]?.contains(where: {
            $0.name == "search.search"
        }) == true {
            lines.append(
                "For web search / internet lookup, prefer `\(GrizzyClawAirFirstPartyToolCatalog.airServerName)` tool `search.search` (and related `search.search_news`, `search.search_images`, `search.search_and_extract`) when listed below — built in; no separate DuckDuckGo MCP."
            )
        } else if discovery.servers["osaurus.search"] != nil {
            lines.append(
                "For web search / internet lookup, prefer `osaurus.search` (tools `search`, `search_news`, `search_images`, `search_and_extract`) when listed below — built in and does not require a separate DuckDuckGo MCP."
            )
        }

        for srv in prioritizedServerOrder(discovery.servers.keys) {
            guard let tools = discovery.servers[srv] else { continue }
            for t in tools {
                guard toolEnabled(srv, t.name) else { continue }
                let short = t.description.trimmingCharacters(in: .whitespacesAndNewlines)
                let desc = short.count > 120 ? String(short.prefix(120)) + "…" : short
                lines.append("- \(srv).\(t.name): \(desc)")
                if t.name == "get_tool_definitions" {
                    lines.append(
                        "  Example: TOOL_CALL = { \"mcp\": \"\(srv)\", \"tool\": \"get_tool_definitions\", \"arguments\": { \"names\": [\"*\"] } }"
                    )
                } else if t.name == "call_tool_by_name" {
                    lines.append(
                        "  Example: TOOL_CALL = { \"mcp\": \"\(srv)\", \"tool\": \"call_tool_by_name\", \"arguments\": { \"name\": \"calendar_create_event\", \"arguments\": {} } }"
                    )
                } else {
                    lines.append("  Example: TOOL_CALL = { \"mcp\": \"\(srv)\", \"tool\": \"\(t.name)\", \"arguments\": {} }")
                }
                if srv == "grizzyclaw", t.name == "create_scheduled_task" {
                    lines.append(
                        "  Required arguments: { \"name\": string, \"cron\": string, \"message\": string, \"mcp_post_action\": optional object }"
                    )
                    lines.append(
                        "  Scheduler example: TOOL_CALL = { \"mcp\": \"grizzyclaw\", \"tool\": \"create_scheduled_task\", \"arguments\": { \"name\": \"Nightly security check\", \"cron\": \"30 23 * * *\", \"message\": \"Run a security audit and write the report to ~/Documents/Security.md\" } }"
                    )
                }
                if srv == "grizzyclaw", t.name == "update_scheduled_task" {
                    lines.append(
                        "  Required: task_id. Optional: name, cron, message, workspace_id, mcp_post_action."
                    )
                }
                if srv == "grizzyclaw", t.name == "delete_scheduled_task" {
                    lines.append(
                        "  Required: task_id from list_scheduled_tasks."
                    )
                }
                if srv == "grizzyclaw", t.name == "delete_all_scheduled_tasks" {
                    lines.append(
                        "  No arguments. Removes every task from scheduled_tasks.json."
                    )
                }
                if srv == "grizzyclaw", t.name == "run_scheduled_task" {
                    lines.append(
                        "  Required: task_id. Optional: wait (default true — returns completed result; false returns status \"started\")."
                    )
                }
            }
        }

        if lines.count <= 3 {
            return ""
        }
        return lines.joined(separator: "\n")
    }

    private static func macuseLowContextServer(
        in discovery: MCPToolsDiscoveryResult,
        toolEnabled: (String, String) -> Bool
    ) -> String? {
        for srv in discovery.servers.keys where srv.lowercased() == "macuse" {
            let tools = discovery.servers[srv] ?? []
            let hasGet = tools.contains(where: { $0.name == "get_tool_definitions" })
            let hasCall = tools.contains(where: { $0.name == "call_tool_by_name" })
            guard hasGet, toolEnabled(srv, "get_tool_definitions") else { continue }
            if hasCall, !toolEnabled(srv, "call_tool_by_name") { continue }
            return srv
        }
        return nil
    }

    private static func filesystemServer(
        in discovery: MCPToolsDiscoveryResult,
        toolEnabled: (String, String) -> Bool
    ) -> String? {
        let candidates = discovery.servers.keys.filter { name in
            let lower = name.lowercased()
            return lower.contains("fast-filesystem") || lower.contains("fast_filesystem")
        }.sorted()
        for srv in candidates {
            guard discovery.servers[srv]?.contains(where: { $0.name == "fast_write_file" }) == true,
                  toolEnabled(srv, "fast_write_file")
            else { continue }
            return srv
        }
        return nil
    }

    /// Surface grizzyclaw and filesystem servers before the long alphabetical tail.
    private static func prioritizedServerOrder(_ servers: Dictionary<String, [MCPToolDescriptor]>.Keys) -> [String] {
        let all = Array(servers)
        func rank(_ name: String) -> Int {
            if name == "grizzyclaw" { return 0 }
            let lower = name.lowercased()
            if lower == "mac-shell" { return 1 }
            if lower.contains("fast-filesystem") || lower.contains("fast_filesystem") { return 2 }
            if name == GrizzyClawAirFirstPartyToolCatalog.airServerName { return 3 }
            return 4
        }
        return all.sorted { lhs, rhs in
            let l = rank(lhs)
            let r = rank(rhs)
            if l != r { return l < r }
            return lhs.localizedCaseInsensitiveCompare(rhs) == .orderedAscending
        }
    }
}
