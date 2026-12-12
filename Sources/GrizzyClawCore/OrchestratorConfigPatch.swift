import Foundation
import Yams

/// Allow-listed YAML plan/apply for `grizzyclaw_config`.
///
/// Safer than a full-document rewrite: secrets are rejected, unknown keys
/// get did-you-mean hints, and `orchestrator:` writes `orchestrator.json`.
public enum OrchestratorConfigPatch {
    public enum Action: String, Sendable {
        case schema
        case plan
        case apply
        case export
    }

    public enum PatchError: Error, LocalizedError {
        case invalidYAML(String)
        case unknownKeys([String], hint: String)
        case rejectedSecrets([String])
        case emptyDocument
        case applyFailed(String)

        public var errorDescription: String? {
            switch self {
            case .invalidYAML(let s): return "Invalid YAML: \(s)"
            case .unknownKeys(let keys, let hint):
                return "Unknown key(s): \(keys.joined(separator: ", ")). \(hint)"
            case .rejectedSecrets(let keys):
                return "Refusing to write secrets via this tool: \(keys.joined(separator: ", ")). Use Preferences."
            case .emptyDocument:
                return "YAML document is empty."
            case .applyFailed(let s):
                return s
            }
        }
    }

    public static let allowedKeys: [String] = [
        "theme", "font_family", "font_size", "compact_mode",
        "default_llm_provider", "default_model",
        "max_tokens", "max_session_messages", "max_context_length",
        "memory_retrieval_limit", "embedding_model", "embedding_provider", "embedding_url",
        "agent_tone", "morning_brief_enabled", "morning_brief_time",
        "auto_start_native_daemon_at_launch", "debug", "log_level",
        "max_agentic_iterations", "agent_reflection_enabled", "agent_plan_before_tools",
        "agent_tool_result_max_chars", "agent_retry_on_tool_failure",
        "session_persistence", "privacy_filter_enabled",
        "privacy_filter_redact_before_cloud_send", "privacy_filter_fail_closed",
        "exec_safe_commands_skip_approval",
        "allowed_directories",
        "hide_dock_icon",
        "orchestrator",
    ]

    public static let secretKeyFragments: [String] = [
        "api_key", "apikey", "secret", "token", "password", "jwt", "credential",
    ]

    public static var allowedKeySummary: String {
        allowedKeys.joined(separator: ", ")
    }

    public static let yamlShape: String = """
        theme: Light
        default_llm_provider: ollama
        default_model: llama3
        max_tokens: 4096
        max_session_messages: 20
        memory_retrieval_limit: 10
        agent_tone: casual
        morning_brief_enabled: false
        auto_start_native_daemon_at_launch: false
        debug: false
        orchestrator:
          name: GrizzyClaw
          system_prompt: ""
          temperature: 0.7
          max_tokens: 16384
        """

    public static func handle(arguments: [String: Any], apply: Bool) -> [String: Any] {
        let actionRaw = string(arguments["action"])?.lowercased() ?? (apply ? "apply" : "plan")
        guard let action = Action(rawValue: actionRaw) else {
            return [
                "ok": false,
                "message": "Unknown action `\(actionRaw)`. Use schema, export, plan, or apply.",
                "expected": "schema | export | plan | apply",
            ]
        }
        switch action {
        case .schema:
            return [
                "ok": true,
                "action": "schema",
                "allowed_keys": allowedKeys,
                "yaml_shape": yamlShape,
                "write_contract": writeContract,
            ]
        case .export:
            return exportPayload(sections: stringArray(arguments["sections"]))
        case .plan, .apply:
            let yaml = string(arguments["yaml"]) ?? string(arguments["document"]) ?? ""
            do {
                let parsed = try parseAndValidate(yaml: yaml)
                if action == .plan {
                    return [
                        "ok": true,
                        "action": "plan",
                        "applied": false,
                        "dry_run": true,
                        "changes": parsed.changeSummaries,
                        "note": "Nothing was written. Call apply with the same YAML to persist. A one-tap approval still gates apply.",
                    ]
                }
                try persist(parsed)
                GrizzyClawNotificationPosting.postOnMain(.grizzyClawConfigYAMLDidChange)
                return [
                    "ok": true,
                    "action": "apply",
                    "applied": true,
                    "changes": parsed.changeSummaries,
                ]
            } catch {
                return [
                    "ok": false,
                    "action": action.rawValue,
                    "applied": false,
                    "message": error.localizedDescription,
                    "retryable": true,
                ]
            }
        }
    }

    public static let writeContract =
        "Apply is the only action that writes. Plan is a dry run. Secrets never belong in YAML. "
        + "After a plan you MUST still call apply. A change is done only when apply returns applied: true."

    // MARK: - Parse

    public struct ParsedDocument {
        public var yamlKeys: [String: Any]
        public var orchestratorPatch: [String: Any]
        public var changeSummaries: [String]
    }

    public static func parseAndValidate(yaml: String) throws -> ParsedDocument {
        let trimmed = yaml.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw PatchError.emptyDocument }
        let parsed: Any?
        do {
            parsed = try Yams.load(yaml: trimmed)
        } catch {
            throw PatchError.invalidYAML(error.localizedDescription)
        }
        guard let root = parsed as? [String: Any], !root.isEmpty else {
            throw PatchError.emptyDocument
        }

        let secretHits = root.keys.filter { keyLooksSecret($0) }
        if !secretHits.isEmpty {
            throw PatchError.rejectedSecrets(secretHits.sorted())
        }

        var unknown: [String] = []
        var yamlKeys: [String: Any] = [:]
        var orch: [String: Any] = [:]
        var summaries: [String] = []

        for (key, value) in root {
            if key == "orchestrator" {
                guard let nested = value as? [String: Any] else {
                    throw PatchError.invalidYAML("orchestrator must be a mapping.")
                }
                let nestedSecrets = nested.keys.filter { keyLooksSecret($0) }
                if !nestedSecrets.isEmpty {
                    throw PatchError.rejectedSecrets(nestedSecrets.map { "orchestrator.\($0)" }.sorted())
                }
                let allowedOrch = Set(["name", "display_name", "system_prompt", "temperature", "max_tokens", "disable_tools"])
                for (ok, ov) in nested {
                    if allowedOrch.contains(ok) {
                        orch[ok] = ov
                        summaries.append("orchestrator.\(ok)")
                    } else {
                        unknown.append("orchestrator.\(ok)")
                    }
                }
                continue
            }
            if allowedKeys.contains(key) {
                yamlKeys[key] = value
                summaries.append(key)
            } else {
                unknown.append(key)
            }
        }

        if !unknown.isEmpty {
            throw PatchError.unknownKeys(unknown.sorted(), hint: didYouMean(unknown))
        }
        return ParsedDocument(yamlKeys: yamlKeys, orchestratorPatch: orch, changeSummaries: summaries.sorted())
    }

    public static func persist(_ parsed: ParsedDocument) throws {
        if !parsed.yamlKeys.isEmpty {
            try mergeYAML(parsed.yamlKeys)
        }
        if !parsed.orchestratorPatch.isEmpty {
            applyOrchestratorPatch(parsed.orchestratorPatch)
        }
    }

    // MARK: - Disk

    private static func mergeYAML(_ patch: [String: Any]) throws {
        let url = GrizzyClawPaths.configYAML
        try GrizzyClawPaths.ensureUserDataDirectoryExists()
        var root: [String: Any] = [:]
        if FileManager.default.fileExists(atPath: url.path) {
            let text = try String(contentsOf: url, encoding: .utf8)
            let parsed = try Yams.load(yaml: text)
            root = (parsed as? [String: Any]) ?? [:]
        }
        for (k, v) in patch {
            if v is NSNull {
                root.removeValue(forKey: k)
            } else {
                root[k] = v
            }
        }
        let out = try Yams.dump(object: root)
        try out.write(to: url, atomically: true, encoding: .utf8)
    }

    private static func applyOrchestratorPatch(_ patch: [String: Any]) {
        var cfg = OrchestratorConfigurationStore.load()
        if let name = string(patch["name"]) ?? string(patch["display_name"]) {
            cfg.displayName = name.isEmpty ? nil : name
        }
        if let prompt = patch["system_prompt"] as? String {
            cfg.systemPrompt = prompt
        }
        if let temp = double(patch["temperature"]) {
            cfg.temperature = min(max(0, temp), 2)
        }
        if let tokens = int(patch["max_tokens"]) {
            cfg.maxTokens = min(max(1, tokens), 128_000)
        }
        if let disable = bool(patch["disable_tools"]) {
            cfg.disableTools = disable
        }
        OrchestratorConfigurationStore.save(cfg)
    }

    private static func exportPayload(sections: [String]) -> [String: Any] {
        let user = (try? UserConfigLoader.loadUserConfigIfPresent()) ?? .empty
        let orch = OrchestratorConfigurationStore.load()
        var doc: [String: Any] = [
            "theme": user.theme,
            "default_llm_provider": user.defaultLlmProvider,
            "default_model": user.defaultModel,
            "max_tokens": user.maxTokens,
            "max_session_messages": user.maxSessionMessages,
            "max_context_length": user.maxContextLength,
            "memory_retrieval_limit": user.memoryRetrievalLimit,
            "session_persistence": user.sessionPersistence,
            "debug": user.debug,
            "orchestrator": [
                "name": orch.effectiveDisplayName,
                "temperature": orch.temperature.map { $0 as Any } ?? NSNull(),
                "max_tokens": orch.maxTokens.map { $0 as Any } ?? NSNull(),
            ],
        ]
        let wanted = Set(sections.map { $0.lowercased() }.filter { !$0.isEmpty })
        if !wanted.isEmpty {
            doc = doc.filter { wanted.contains($0.key.lowercased()) || ($0.key == "orchestrator" && wanted.contains("orchestrator")) }
        }
        let yaml = (try? Yams.dump(object: doc)) ?? ""
        return [
            "ok": true,
            "action": "export",
            "yaml": yaml,
            "yaml_shape": yamlShape,
        ]
    }

    // MARK: - Helpers

    private static func keyLooksSecret(_ key: String) -> Bool {
        let k = key.lowercased()
        if k == "max_tokens" || k == "max_completion_tokens" || k == "tokens" { return false }
        return secretKeyFragments.contains { k.contains($0) }
    }

    private static func didYouMean(_ unknown: [String]) -> String {
        var hints: [String] = []
        for key in unknown {
            let leaf = key.split(separator: ".").last.map(String.init) ?? key
            if let best = allowedKeys.min(by: { levenshtein(leaf, $0) < levenshtein(leaf, $1) }),
               levenshtein(leaf, best) <= 3
            {
                hints.append("\(key) → \(best)")
            }
        }
        if hints.isEmpty {
            return "Valid keys: \(allowedKeySummary)."
        }
        return "Did you mean: \(hints.joined(separator: "; "))? Valid keys: \(allowedKeySummary)."
    }

    private static func levenshtein(_ a: String, _ b: String) -> Int {
        let s = Array(a.lowercased())
        let t = Array(b.lowercased())
        if s.isEmpty { return t.count }
        if t.isEmpty { return s.count }
        var prev = Array(0...t.count)
        for i in 1...s.count {
            var cur = [Int](repeating: 0, count: t.count + 1)
            cur[0] = i
            for j in 1...t.count {
                let cost = s[i - 1] == t[j - 1] ? 0 : 1
                cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + cost)
            }
            prev = cur
        }
        return prev[t.count]
    }

    private static func string(_ value: Any?) -> String? {
        guard let value else { return nil }
        if let s = value as? String {
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? nil : t
        }
        return nil
    }

    private static func stringArray(_ value: Any?) -> [String] {
        if let a = value as? [String] { return a }
        if let a = value as? [Any] {
            return a.compactMap { string($0) }
        }
        if let s = string(value) { return [s] }
        return []
    }

    private static func double(_ value: Any?) -> Double? {
        if let d = value as? Double { return d }
        if let i = value as? Int { return Double(i) }
        if let s = value as? String { return Double(s) }
        return nil
    }

    private static func int(_ value: Any?) -> Int? {
        if let i = value as? Int { return i }
        if let d = value as? Double { return Int(d) }
        if let s = value as? String { return Int(s) }
        return nil
    }

    private static func bool(_ value: Any?) -> Bool? {
        if let b = value as? Bool { return b }
        if let s = (value as? String)?.lowercased() {
            if ["true", "yes", "1"].contains(s) { return true }
            if ["false", "no", "0"].contains(s) { return false }
        }
        return nil
    }
}
