import Foundation

/// Which LLM providers appear in the chat model selector (`llm_providers_disabled` in `config.yaml`).
///
/// Missing keys default to **enabled**, except `lmstudio_v1` which stays off until `lmstudio_v1_enabled` is true
/// (legacy flag) or it is removed from the disabled list after an explicit enable.
public enum LLMProviderAvailability: Sendable {
    public static let yamlKey = "llm_providers_disabled"

    public static func canonicalize(_ raw: String) -> String {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch t {
        case "lmstudio-v1": return "lmstudio_v1"
        case "opencode-zen", "opencode": return "opencode_zen"
        case "azure_openai", "azure-openai": return "azure"
        default: return t
        }
    }

    public static func parseDisabled(_ value: Any?) -> Set<String> {
        var out = Set<String>()
        if let a = value as? [Any] {
            for item in a {
                let s = canonicalize(String(describing: item))
                if !s.isEmpty, s != "<null>" { out.insert(s) }
            }
            return out
        }
        if let s = value as? String {
            for part in s.split(separator: ",") {
                let c = canonicalize(String(part))
                if !c.isEmpty { out.insert(c) }
            }
        }
        return out
    }

    public static func isEnabled(
        _ providerId: String,
        disabled: Set<String>,
        lmstudioV1LegacyEnabled: Bool,
        customProviderName: String = "custom"
    ) -> Bool {
        let id = canonicalize(providerId)
        let custom = canonicalize(customProviderName.isEmpty ? "custom" : customProviderName)
        let aliases: Set<String> = {
            var s: Set<String> = [id]
            if id == "custom" || id == custom {
                s.insert("custom")
                s.insert(custom)
            }
            return s
        }()
        if !disabled.isDisjoint(with: aliases) {
            return false
        }
        if id == "lmstudio_v1" {
            return lmstudioV1LegacyEnabled
        }
        return true
    }
}
