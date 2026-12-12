import Foundation

/// Parses `@slug` mentions used for swarm specialist handoff.
public enum SwarmMentionParser {
    public static func mentionSlugs(in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(
            pattern: #"(?<![A-Za-z0-9._])@([A-Za-z][A-Za-z0-9_]{1,63})"#
        ) else { return [] }
        let ns = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        var seen = Set<String>()
        var out: [String] = []
        for match in matches {
            guard match.numberOfRanges >= 2 else { continue }
            let slug = ns.substring(with: match.range(at: 1)).lowercased()
            if seen.insert(slug).inserted {
                out.append(slug)
            }
        }
        return out
    }

    public static func promptForMention(slug: String, fullText: String) -> String {
        let needle = "@\(slug)"
        let lines = fullText.components(separatedBy: .newlines)
        if let line = lines.first(where: { $0.lowercased().contains(needle.lowercased()) }) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        return fullText.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

public enum SwarmSpawnFailure: Error, Sendable, Equatable {
    case emptyPrompt
    case emptyWorkspace
    case disabled
    case maxChildren(limit: Int)
    case maxDepth(limit: Int)
    case workspaceNotFound

    public var message: String {
        switch self {
        case .emptyPrompt: return "Missing required argument `prompt`."
        case .emptyWorkspace: return "No workspace context for sub-agent spawn."
        case .disabled: return "Sub-agents are disabled for this workspace."
        case .maxChildren(let limit): return "This workspace already has \(limit) active sub-agent(s)."
        case .maxDepth(let limit): return "Sub-agent depth limit (\(limit)) reached."
        case .workspaceNotFound: return "Target workspace was not found."
        }
    }
}

public struct SwarmDelegation: Sendable, Equatable {
    public let slug: String
    public let runId: String

    public var displayLine: String { "@\(slug) (\(runId))" }
}

/// Native @mention auto-delegate from a leader assistant reply.
public enum SwarmAutoDelegate {
    /// Spawns specialist runs and returns the started delegations.
    public static func spawnFromAssistantReply(
        assistantText: String,
        leader: WorkspaceRecord,
        workspaces: [WorkspaceRecord]
    ) async -> [SwarmDelegation] {
        guard leader.config?.bool(forKey: "swarm_auto_delegate") == true else { return [] }
        guard leader.interAgentEnabled else { return [] }
        let channel = SwarmSetupModels.channelNormalized(leader.config?.string(forKey: "inter_agent_channel") ?? "")
        let slugs = SwarmMentionParser.mentionSlugs(in: assistantText)
        guard !slugs.isEmpty else { return [] }

        var started: [SwarmDelegation] = []
        for slug in slugs {
            guard let target = workspaces.first(where: {
                $0.id != leader.id
                    && $0.interAgentEnabled
                    && $0.mentionSlug.lowercased() == slug
            }) else { continue }
            let targetChannel = SwarmSetupModels.channelNormalized(target.config?.string(forKey: "inter_agent_channel") ?? "")
            guard targetChannel == channel else { continue }
            let prompt = SwarmMentionParser.promptForMention(slug: slug, fullText: assistantText)
            let outcome = await GrizzyClawSubagentRegistry.shared.trySpawn(
                workspaceId: target.id,
                prompt: prompt,
                title: "@\(slug)",
                mode: "mention",
                depth: 1,
                requireSubagentsEnabled: false
            )
            switch outcome {
            case .success(let id):
                GrizzyClawSwarmActivityStore.appendLine(
                    "DELEGATE \(leader.name) → \(target.name) @\(slug) run \(id)"
                )
                started.append(SwarmDelegation(slug: slug, runId: id))
            case .failure(let err):
                GrizzyClawSwarmActivityStore.appendLine(
                    "DELEGATE failed \(leader.name) → @\(slug): \(err.message)"
                )
            }
        }
        return started
    }
}

/// Merges specialist replies into one leader synthesis prompt when `swarm_consensus` is on.
public enum SwarmConsensus {
    public static func isEnabled(for leader: WorkspaceRecord) -> Bool {
        leader.config?.bool(forKey: "swarm_consensus") == true
    }

    public static func waitTimeoutSeconds(for leader: WorkspaceRecord) -> TimeInterval {
        let configured = leader.config?.int(forKey: "subagents_run_timeout_seconds") ?? 0
        if configured > 0 { return TimeInterval(configured) }
        return 90
    }

    public static func synthesisPrompt(
        userQuery: String,
        specialistReplies: [(slug: String, reply: String)]
    ) -> String {
        var lines: [String] = [
            "You are the swarm leader. Synthesize the specialist replies below into one final answer for the user.",
            "Do not mention @delegations or ask specialists again. Prefer concrete conclusions; note disagreements briefly.",
            "",
            "User request:",
            userQuery.trimmingCharacters(in: .whitespacesAndNewlines),
            "",
            "Specialist replies:",
        ]
        for item in specialistReplies {
            let reply = item.reply.trimmingCharacters(in: .whitespacesAndNewlines)
            lines.append("### @\(item.slug)")
            lines.append(reply.isEmpty ? "(no reply)" : reply)
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }

    public static func transcriptNote(specialistReplies: [(slug: String, reply: String)]) -> String {
        let names = specialistReplies.map { "@\($0.slug)" }.joined(separator: ", ")
        return "[Swarm consensus] Received replies from \(names). Synthesizing a single leader answer."
    }
}
