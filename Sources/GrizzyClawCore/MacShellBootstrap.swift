import Foundation

/// Seeds mac-shell-mcp with shell runners agents need for scripts (`bash script.sh`).
public enum MacShellBootstrap {
    @MainActor private static var didSeedThisProcess = false

    /// Whitelist `bash` / `sh` / `zsh` as safe on the persistent mac-shell MCP session.
    @MainActor
    public static func seedDefaultWhitelistIfNeeded(mcpServersFile: String) async {
        guard !didSeedThisProcess else { return }
        didSeedThisProcess = true

        let path = (mcpServersFile.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "~/.grizzyclaw/grizzyclaw.json" : mcpServersFile) as NSString
        let expanded = path.expandingTildeInPath
        guard let rows = try? MCPServersFileIO.load(url: URL(fileURLWithPath: expanded)) else { return }
        guard rows.contains(where: {
            $0.enabled && $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "mac-shell"
        }) else { return }

        let shells: [(String, String)] = [
            ("bash", "Run shell scripts (GrizzyClaw default)"),
            ("sh", "POSIX shell"),
            ("zsh", "Zsh shell"),
        ]
        for (cmd, desc) in shells {
            do {
                _ = try await MCPToolCaller.call(
                    mcpServersFile: expanded,
                    mcpServer: "mac-shell",
                    tool: "add_to_whitelist",
                    arguments: [
                        "command": cmd,
                        "securityLevel": "safe",
                        "description": desc,
                    ]
                )
            } catch {
                GrizzyClawLog.error("mac-shell bootstrap whitelist \(cmd): \(error.localizedDescription)")
            }
        }
        GrizzyClawLog.info("mac-shell: seeded bash/sh/zsh whitelist for script execution")
    }
}
