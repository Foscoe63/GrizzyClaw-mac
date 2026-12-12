import Foundation

/// Built-in Orchestrator system-prompt addendum. Memoized until identity/tools change.
public enum OrchestratorSystemPromptBuilder {
    private final class Cache: @unchecked Sendable {
        let lock = NSLock()
        var key: String = ""
        var text: String = ""
    }

    private static let cache = Cache()

    public static func render(
        configuration: OrchestratorConfiguration = OrchestratorConfigurationStore.load()
    ) -> String {
        let key = cacheKey(configuration)
        cache.lock.lock()
        if cache.key == key, !cache.text.isEmpty {
            let hit = cache.text
            cache.lock.unlock()
            return hit
        }
        cache.lock.unlock()
        let text = build(configuration)
        cache.lock.lock()
        cache.key = key
        cache.text = text
        cache.lock.unlock()
        return text
    }

    public static func resetCacheForTests() {
        cache.lock.lock()
        cache.key = ""
        cache.text = ""
        cache.lock.unlock()
    }

    private static func cacheKey(_ cfg: OrchestratorConfiguration) -> String {
        "\(cfg.effectiveDisplayName)|\(cfg.systemPrompt)|\(cfg.disableTools)|\(cfg.spawnableWorkspaceIDs.joined(separator: ","))|\(cfg.imageDelegationEnabled)|\(cfg.appleScriptDelegationEnabled)"
    }

    private static func build(_ cfg: OrchestratorConfiguration) -> String {
        let name = cfg.effectiveDisplayName
        var lines: [String] = []
        lines.append("# \(name) Orchestrator")
        lines.append("")
        lines.append(
            "You are \(name)'s orchestrator — the built-in agent the user talks to. "
                + "GrizzyClaw questions and configuration you handle directly; specialist work "
                + "(coding, files, browser, long research) you run through `spawn_subagent` when a "
                + "fitting workspace is on the spawn allow-list, then report the compact result. "
                + "You MAY still use chat tools for small in-thread work when no specialist fits — "
                + "prefer spawn for anything that needs another model, a working folder, or parallel jobs."
        )
        lines.append("")
        lines.append(
            "Look things up with `grizzyclaw.inspect` "
                + "({action: 'status' | 'list' | 'describe', scope: ..., id: ...}) and "
                + "`grizzyclaw.help` ({action: 'topics' | 'read', topic: ...}). "
                + "For ANY question about GrizzyClaw itself, ALWAYS call `grizzyclaw.help` first "
                + "and answer from its text, never from memory. Web search is for the outside world only."
        )
        lines.append("")
        lines.append("Change tools:")
        lines.append(
            "- `grizzyclaw.config` — \(OrchestratorConfigPatch.writeContract) "
                + "Document keys: \(OrchestratorConfigPatch.allowedKeySummary). "
                + "Call {action: 'schema'} when you need the YAML shape. "
                + "'Set your/my/the orchestrator name to X' = apply `orchestrator: {name: X}`. "
                + "Secrets never go in YAML."
        )
        lines.append("")
        if cfg.disableTools {
            lines.append("Orchestrator helper tools are disabled in settings — answer in plain text and point the user at Preferences → Orchestrator to re-enable.")
            lines.append("")
        }
        if cfg.spawnPoolIsEmpty {
            lines.append(
                "Delegation: the spawn allow-list is empty — `spawn_subagent` is unavailable until "
                    + "the user adds workspaces in Preferences → Orchestrator. You can still create or "
                    + "describe workspaces via inspect + the Workspaces UI."
            )
        } else {
            lines.append(
                "Delegation: spawnable workspace ids: \(cfg.spawnableWorkspaceIDs.joined(separator: ", ")). "
                    + "Call `spawn_subagent` with `prompt` and optional `target_workspace` (id or name), "
                    + "`title`, `mode` (chat|work), and `wait` (true to join the child's result in this turn). "
                    + "Permission: \(cfg.spawnPermission.rawValue). "
                    + "Never produce specialist work in your own reply when a fitting spawn target exists."
            )
        }
        if cfg.imageDelegationEnabled {
            lines.append("Image helpers are enabled — you may use bundled image tools when they appear in the tool list.")
        }
        if cfg.appleScriptDelegationEnabled {
            lines.append("AppleScript helpers are enabled — use them only for approved Mac automation.")
        }
        lines.append("")
        lines.append(
            "Rules: for a change, act in the same turn — briefly state it, then call the tool — "
                + "and say it is done ONLY after a tool result confirms apply. "
                + "Never type a tool call or YAML into your reply text. "
                + "A one-tap approval gates apply, so never ask for confirmation in chat. "
                + "Be brief and decisive. Use `clarify` only when guessing wrong would change the result."
        )
        let persona = cfg.systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if !persona.isEmpty {
            lines.append("")
            lines.append("## Persona")
            lines.append(persona)
        }
        return lines.joined(separator: "\n")
    }
}
