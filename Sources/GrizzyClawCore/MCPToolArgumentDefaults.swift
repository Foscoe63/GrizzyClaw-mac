import Foundation

/// Fills required MCP arguments the model often omits (notably Macuse Low Context Mode).
public enum MCPToolArgumentDefaults {
    /// Macuse `get_tool_definitions` requires `names` (e.g. `["*"]` or `"calendar_*"`). Empty calls 400.
    public static func applyingDefaults(tool: String, arguments: [String: Any]) -> [String: Any] {
        var args = arguments
        let name = tool.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard name == "get_tool_definitions" else { return args }
        if let existing = args["names"] as? [Any] {
            let cleaned = existing.compactMap { value -> String? in
                let s = String(describing: value).trimmingCharacters(in: .whitespacesAndNewlines)
                return s.isEmpty ? nil : s
            }
            if cleaned.isEmpty {
                args["names"] = ["*"]
            } else {
                args["names"] = cleaned
            }
            return args
        }
        if let s = args["names"] as? String {
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            args["names"] = t.isEmpty ? ["*"] : [t]
            return args
        }
        args["names"] = ["*"]
        return args
    }
}
