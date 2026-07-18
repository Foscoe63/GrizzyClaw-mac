import Foundation
import Yams

/// Reads Telegram settings from `~/.grizzyclaw/config.yaml` (Preferences → Telegram tab).
public enum GrizzyClawTelegramConfig {
    public struct Settings: Sendable, Equatable {
        public let botToken: String?
        public let webhookURL: String?
        public let proxy: String?

        public var pollingEnabled: Bool {
            guard let botToken, !botToken.isEmpty else { return false }
            let hook = webhookURL?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return hook.isEmpty
        }
    }

    public static func load(at url: URL = GrizzyClawPaths.configYAML) -> Settings {
        guard FileManager.default.fileExists(atPath: url.path),
              let text = try? String(contentsOf: url, encoding: .utf8),
              let dict = (try? Yams.load(yaml: text)) as? [String: Any]
        else {
            return Settings(botToken: nil, webhookURL: nil, proxy: nil)
        }
        return Settings(
            botToken: sanitizeToken(dict["telegram_bot_token"] as? String),
            webhookURL: optionalString(dict["telegram_webhook_url"]),
            proxy: optionalString(dict["telegram_proxy"])
        )
    }

    /// Workspace id for inbound Telegram messages (first `telegram_enabled` workspace, else active).
    public static func inboundWorkspaceId() -> String? {
        guard let index = try? WorkspaceIndexLoader.load(from: GrizzyClawPaths.workspacesJSON) else {
            return nil
        }
        if let enabled = index.workspaces.first(where: { $0.config?.bool(forKey: "telegram_enabled") == true }) {
            return enabled.id
        }
        return index.activeWorkspaceId ?? index.workspaces.first?.id
    }

    private static func optionalString(_ raw: Any?) -> String? {
        guard let s = raw as? String else { return nil }
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }

    private static func sanitizeToken(_ raw: String?) -> String? {
        guard var t = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
        if t.hasPrefix("bot") { t = String(t.dropFirst(3)) }
        t = t.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }
}
