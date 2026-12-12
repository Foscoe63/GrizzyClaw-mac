import Foundation
import GrizzyClawCore

/// Handlers for agent self-management: watchers, MCP servers, workspaces.
/// Secrets never pass through here; env/header values are masked on read.
public enum GrizzyClawSelfManagementTools {
    public static func handles(_ tool: String) -> Bool {
        SelfManagementToolDescriptors.toolNames.contains(tool)
    }

    public static func handle(tool: String, arguments: [String: Any], config: UserConfigSnapshot) -> String {
        let name = "grizzyclaw.\(tool)"
        do {
            switch tool {
            case "list_watchers": return ToolEnvelope.success(tool: name, result: ["watchers": try listWatchers()])
            case "create_watcher": return ToolEnvelope.success(tool: name, result: try createWatcher(arguments, config))
            case "update_watcher": return ToolEnvelope.success(tool: name, result: try updateWatcher(arguments, config))
            case "delete_watcher": return ToolEnvelope.success(tool: name, result: try deleteWatcher(arguments))
            case "list_mcp_servers": return ToolEnvelope.success(tool: name, result: ["servers": try listMCP(config)])
            case "add_mcp_server": return ToolEnvelope.success(tool: name, result: try addMCP(arguments, config))
            case "update_mcp_server": return ToolEnvelope.success(tool: name, result: try updateMCP(arguments, config))
            case "remove_mcp_server": return ToolEnvelope.success(tool: name, result: try removeMCP(arguments, config))
            case "set_mcp_server_enabled": return ToolEnvelope.success(tool: name, result: try setMCPEnabled(arguments, config))
            case "list_workspaces": return ToolEnvelope.success(tool: name, result: try listWorkspaces())
            case "create_workspace": return ToolEnvelope.success(tool: name, result: try createWorkspace(arguments))
            case "update_workspace": return ToolEnvelope.success(tool: name, result: try updateWorkspace(arguments))
            default:
                return ToolEnvelope.failure(tool: name, kind: "unknown_tool", message: "Unknown tool.")
            }
        } catch let e as SelfManagementError {
            return ToolEnvelope.failure(tool: name, kind: "invalid_args", message: e.message, field: e.field)
        } catch {
            return ToolEnvelope.fromError(error, tool: name)
        }
    }

    struct SelfManagementError: Error {
        let message: String
        var field: String? = nil
    }

    // MARK: - Argument helpers

    private static func str(_ a: [String: Any], _ k: String) -> String? {
        guard let s = (a[k] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
        return s
    }

    private static func bool(_ a: [String: Any], _ k: String) -> Bool? {
        if let b = a[k] as? Bool { return b }
        if let n = a[k] as? NSNumber { return n.boolValue }
        if let s = (a[k] as? String)?.lowercased() {
            if ["true", "1", "yes"].contains(s) { return true }
            if ["false", "0", "no"].contains(s) { return false }
        }
        return nil
    }

    private static func int(_ a: [String: Any], _ k: String) -> Int? {
        if let i = a[k] as? Int { return i }
        if let d = a[k] as? Double { return Int(d) }
        if let s = a[k] as? String { return Int(s) }
        return nil
    }

    private static func strings(_ a: [String: Any], _ k: String) -> [String]? {
        guard let arr = a[k] as? [Any] else { return nil }
        return arr.compactMap { ($0 as? String)?.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    // MARK: - Watchers

    private static func watcherDict(_ w: FolderWatcherRecord) -> [String: Any] {
        var d: [String: Any] = [
            "watcher_id": w.id, "name": w.name, "instructions": w.instructions,
            "watch_path": w.watchPath, "recursive": w.recursive, "responsiveness": w.responsiveness,
            "enabled": w.enabled, "include_globs": w.includeGlobs, "exclude_globs": w.excludeGlobs,
            "max_convergence": w.maxConvergence,
        ]
        if let ws = w.workspaceId { d["workspace_id"] = ws }
        if let e = w.lastError { d["last_error"] = e }
        return d
    }

    private static func listWatchers() throws -> [[String: Any]] {
        try WatchersPersistence.loadAll().map(watcherDict)
    }

    private static func requireAllowedPath(_ raw: String, _ config: UserConfigSnapshot) throws -> String {
        let expanded = (raw as NSString).expandingTildeInPath
        let dirs = AllowedDirectoriesPolicy.effectiveDirectories(from: config)
        guard AllowedDirectoriesPolicy.isPathAllowed(expanded, allowedDirectories: dirs) else {
            throw SelfManagementError(
                message: "`\(raw)` is outside Allowed Directories. Ask the user to add it in Preferences → Allowed Directories.",
                field: "watch_path")
        }
        return expanded
    }

    private static func applyWatcherFields(_ w: inout FolderWatcherRecord, _ a: [String: Any], _ config: UserConfigSnapshot) throws {
        if let v = str(a, "name") { w.name = v }
        if let v = str(a, "instructions") { w.instructions = v }
        if let v = str(a, "watch_path") { w.watchPath = try requireAllowedPath(v, config) }
        if let v = bool(a, "recursive") { w.recursive = v }
        if let v = str(a, "responsiveness") {
            guard ["fast", "balanced", "patient"].contains(v.lowercased()) else {
                throw SelfManagementError(message: "responsiveness must be fast, balanced or patient.", field: "responsiveness")
            }
            w.responsiveness = v.lowercased()
        }
        if let v = bool(a, "enabled") { w.enabled = v }
        if let v = strings(a, "include_globs") { w.includeGlobs = v }
        if let v = strings(a, "exclude_globs") { w.excludeGlobs = v }
        if let v = int(a, "max_convergence") { w.maxConvergence = min(max(1, v), 20) }
        if let v = str(a, "workspace_id") { w.workspaceId = v }
    }

    private static func createWatcher(_ a: [String: Any], _ config: UserConfigSnapshot) throws -> [String: Any] {
        for k in ["name", "instructions", "watch_path"] where str(a, k) == nil {
            throw SelfManagementError(message: "Missing required argument `\(k)`.", field: k)
        }
        var w = FolderWatcherRecord.makeNew()
        try applyWatcherFields(&w, a, config)
        try WatchersPersistence.save(w)
        return watcherDict(w)
    }

    private static func updateWatcher(_ a: [String: Any], _ config: UserConfigSnapshot) throws -> [String: Any] {
        guard let id = str(a, "watcher_id") else { throw SelfManagementError(message: "Missing `watcher_id`.", field: "watcher_id") }
        guard var w = try WatchersPersistence.loadAll().first(where: { $0.id == id }) else {
            throw SelfManagementError(message: "No watcher with id `\(id)`.", field: "watcher_id")
        }
        try applyWatcherFields(&w, a, config)
        try WatchersPersistence.save(w)
        return watcherDict(w)
    }

    private static func deleteWatcher(_ a: [String: Any]) throws -> [String: Any] {
        guard let id = str(a, "watcher_id") else { throw SelfManagementError(message: "Missing `watcher_id`.", field: "watcher_id") }
        guard try WatchersPersistence.loadAll().contains(where: { $0.id == id }) else {
            throw SelfManagementError(message: "No watcher with id `\(id)`.", field: "watcher_id")
        }
        try WatchersPersistence.delete(id: id)
        return ["deleted": id]
    }

    // MARK: - MCP servers

    private static func mcpURL(_ config: UserConfigSnapshot) -> URL {
        MCPServersFileIO.resolveJSONURL(mcpServersFile: config.mcpServersFile)
    }

    private static func masked(_ row: MCPServerRow) -> [String: Any] {
        var d = row.dictionary
        for key in ["env", "headers"] {
            if let m = d[key] as? [String: Any] { d[key] = Dictionary(uniqueKeysWithValues: m.keys.map { ($0, "***") }) }
        }
        d["name"] = row.name
        d["enabled"] = row.enabled
        return d
    }

    private static func listMCP(_ config: UserConfigSnapshot) throws -> [[String: Any]] {
        try MCPServersFileIO.load(url: mcpURL(config)).map(masked)
    }

    private static func fill(_ dict: inout [String: Any], from a: [String: Any]) {
        if let v = str(a, "url") { dict["url"] = v }
        if let v = str(a, "command") { dict["command"] = v }
        if let v = strings(a, "args") { dict["args"] = v }
        if let v = a["env"] as? [String: Any] { dict["env"] = v }
        if let v = a["headers"] as? [String: Any] { dict["headers"] = v }
    }

    private static func addMCP(_ a: [String: Any], _ config: UserConfigSnapshot) throws -> [String: Any] {
        var dict: [String: Any] = [:]
        var name = str(a, "name")
        if let quick = str(a, "quick_add"), let parsed = MCPServersFileIO.parseQuickAdd(quick) {
            name = name ?? (parsed["name"] as? String)
            dict = parsed.filter { $0.key != "name" }
        }
        fill(&dict, from: a)
        guard let name else { throw SelfManagementError(message: "Missing `name`.", field: "name") }
        guard dict["url"] != nil || dict["command"] != nil else {
            throw SelfManagementError(message: "Provide `url`, or `command` (+`args`), or `quick_add`.")
        }
        let url = mcpURL(config)
        var rows = try MCPServersFileIO.load(url: url)
        guard !rows.contains(where: { $0.name == name }) else {
            throw SelfManagementError(message: "Server `\(name)` already exists; use update_mcp_server.", field: "name")
        }
        rows.append(MCPServerRow(name: name, enabled: bool(a, "enabled") ?? true, dictionary: dict))
        try MCPServersFileIO.save(url: url, servers: rows)
        return ["added": name, "file": url.path]
    }

    private static func updateMCP(_ a: [String: Any], _ config: UserConfigSnapshot) throws -> [String: Any] {
        guard let name = str(a, "name") else { throw SelfManagementError(message: "Missing `name`.", field: "name") }
        let url = mcpURL(config)
        var rows = try MCPServersFileIO.load(url: url)
        guard let i = rows.firstIndex(where: { $0.name == name }) else {
            throw SelfManagementError(message: "No MCP server named `\(name)`.", field: "name")
        }
        fill(&rows[i].dictionary, from: a)
        if let e = bool(a, "enabled") { rows[i].enabled = e }
        try MCPServersFileIO.save(url: url, servers: rows)
        return ["updated": name]
    }

    private static func removeMCP(_ a: [String: Any], _ config: UserConfigSnapshot) throws -> [String: Any] {
        guard let name = str(a, "name") else { throw SelfManagementError(message: "Missing `name`.", field: "name") }
        let url = mcpURL(config)
        var rows = try MCPServersFileIO.load(url: url)
        guard rows.contains(where: { $0.name == name }) else {
            throw SelfManagementError(message: "No MCP server named `\(name)`.", field: "name")
        }
        rows.removeAll { $0.name == name }
        try MCPServersFileIO.save(url: url, servers: rows)
        return ["removed": name]
    }

    private static func setMCPEnabled(_ a: [String: Any], _ config: UserConfigSnapshot) throws -> [String: Any] {
        guard let name = str(a, "name") else { throw SelfManagementError(message: "Missing `name`.", field: "name") }
        guard let enabled = bool(a, "enabled") else { throw SelfManagementError(message: "Missing `enabled`.", field: "enabled") }
        return try updateMCP(["name": name, "enabled": enabled], config)
    }

    // MARK: - Workspaces

    private static func loadWorkspaces() throws -> WorkspacesFile {
        let url = GrizzyClawPaths.workspacesJSON
        if FileManager.default.fileExists(atPath: url.path) { return try WorkspaceIndexLoader.loadFile(from: url) }
        return WorkspacesFile(activeWorkspaceId: nil, baselineWorkspaceId: nil, workspaces: [])
    }

    private static func listWorkspaces() throws -> [String: Any] {
        let f = try loadWorkspaces()
        return [
            "active_workspace_id": f.activeWorkspaceId as Any,
            "workspaces": f.workspaces.map { w -> [String: Any] in
                ["workspace_id": w.id, "name": w.name, "description": w.description ?? "",
                 "llm_provider": w.config?.string(forKey: "llm_provider") ?? "",
                 "llm_model": w.config?.string(forKey: "llm_model") ?? ""]
            },
        ]
    }

    private static func mergedConfig(_ base: JSONValue?, _ a: [String: Any]) -> JSONValue {
        var obj: [String: JSONValue] = [:]
        if case .object(let o)? = base { obj = o }
        if let v = str(a, "system_prompt") { obj["system_prompt"] = .string(v) }
        if let v = str(a, "llm_provider") { obj["llm_provider"] = .string(v) }
        if let v = str(a, "llm_model") { obj["llm_model"] = .string(v) }
        if let d = a["temperature"] as? Double { obj["temperature"] = .double(min(max(0, d), 2)) }
        if let i = int(a, "max_tokens") { obj["max_tokens"] = .int(min(max(1, i), 128_000)) }
        return .object(obj)
    }

    private static func createWorkspace(_ a: [String: Any]) throws -> [String: Any] {
        guard let name = str(a, "name") else { throw SelfManagementError(message: "Missing `name`.", field: "name") }
        var f = try loadWorkspaces()
        let w = WorkspaceRecord.makeNew(
            id: UUID().uuidString.lowercased(), name: name, description: str(a, "description"),
            icon: str(a, "icon") ?? "🤖", color: str(a, "color") ?? "#007AFF",
            order: (f.workspaces.compactMap(\.order).max() ?? -1) + 1,
            config: mergedConfig(nil, a))
        f.workspaces.append(w)
        try WorkspaceIndexLoader.save(f, to: GrizzyClawPaths.workspacesJSON)
        return ["workspace_id": w.id, "name": w.name, "note": "Reopen the Workspaces list if it does not appear immediately."]
    }

    private static func updateWorkspace(_ a: [String: Any]) throws -> [String: Any] {
        guard let id = str(a, "workspace_id") else { throw SelfManagementError(message: "Missing `workspace_id`.", field: "workspace_id") }
        var f = try loadWorkspaces()
        guard let i = f.workspaces.firstIndex(where: { $0.id == id }) else {
            throw SelfManagementError(message: "No workspace with id `\(id)`.", field: "workspace_id")
        }
        let w = f.workspaces[i]
        f.workspaces[i] = w.updatingFields(
            name: str(a, "name") ?? w.name, description: str(a, "description") ?? w.description,
            icon: str(a, "icon") ?? w.icon ?? "🤖", color: str(a, "color") ?? w.color ?? "#007AFF",
            order: w.order ?? i, config: mergedConfig(w.config, a))
        try WorkspaceIndexLoader.save(f, to: GrizzyClawPaths.workspacesJSON)
        return ["updated": id]
    }
}
