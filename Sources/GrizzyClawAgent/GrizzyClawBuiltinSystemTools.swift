import Foundation
import GrizzyClawCore

extension GrizzyClawInternalToolStubs {
    /// Enforces the per-agent switches at execution time (hiding the tool from the prompt is not enough).
    static func builtinToolDenied(tool: String, workspaceId: String?) -> String? {
        guard BuiltinSystemTools.filesystemToolNames.contains(tool) || BuiltinSystemTools.shellToolNames.contains(tool) else {
            return nil
        }
        var cfg: JSONValue?
        if let id = workspaceId,
           let file = try? WorkspaceIndexLoader.loadFile(from: GrizzyClawPaths.workspacesJSON) {
            cfg = file.workspaces.first(where: { $0.id == id })?.config
        }
        if BuiltinSystemTools.isAllowed(tool: tool, config: cfg) { return nil }
        let key = BuiltinSystemTools.shellToolNames.contains(tool) ? "Shell" : "Filesystem"
        return ToolEnvelope.failure(
            tool: "grizzyclaw.\(tool)", kind: "tool_disabled",
            message: "Built-in \(key) tools are turned off for this agent. Enable them in the workspace editor → Tools.")
    }

    static func builtinSystemTool(tool: String, arguments a: [String: Any]) -> String {
        let name = "grizzyclaw.\(tool)"
        func s(_ k: String) -> String { (a[k] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }
        func finish(_ r: [String: Any]) -> String {
            (r["ok"] as? Bool) == true
                ? ToolEnvelope.success(tool: name, result: r)
                : ToolEnvelope.failure(tool: name, kind: "fs_error", message: (r["error"] as? String) ?? "Failed")
        }
        switch tool {
        case "file_info": return finish(AllowedDirectoriesFileSystemService.fileInfo(path: s("path")))
        case "move_file":
            return finish(AllowedDirectoriesFileSystemService.moveFile(
                from: s("from"), to: s("to"), overwrite: (a["overwrite"] as? Bool) ?? false))
        case "search_files":
            return finish(AllowedDirectoriesFileSystemService.searchFiles(
                root: s("root"), name: s("name"), contains: s("contains"), limit: (a["limit"] as? Int) ?? 50))
        default:
            let res = BuiltinShellService.run(
                command: s("command"), cwd: s("cwd").isEmpty ? nil : s("cwd"),
                timeoutSeconds: a["timeout_seconds"] as? Int)
            return ToolEnvelope.success(tool: name, result: res)
        }
    }
}
