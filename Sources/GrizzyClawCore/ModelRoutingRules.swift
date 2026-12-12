import Foundation

/// A single rule that can redirect a prompt to a specific provider+model.
/// Rules are evaluated in order; first match wins.
public struct ModelRoutingRule: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var enabled: Bool

    /// Match conditions (all non-nil conditions must match for the rule to fire).
    public var matchKeywords: [String]?       // Any keyword present in prompt triggers
    public var matchRegex: String?            // Regex pattern against the prompt text
    public var minTokenEstimate: Int?         // Fires when estimated prompt tokens exceed this
    public var maxTokenEstimate: Int?         // Fires when estimated prompt tokens are below this
    public var matchWorkspaceIds: [String]?   // Only applies to these workspaces

    /// Target routing when the rule fires.
    public var targetProvider: String
    public var targetModel: String

    public init(
        id: String = UUID().uuidString,
        name: String,
        enabled: Bool = true,
        matchKeywords: [String]? = nil,
        matchRegex: String? = nil,
        minTokenEstimate: Int? = nil,
        maxTokenEstimate: Int? = nil,
        matchWorkspaceIds: [String]? = nil,
        targetProvider: String,
        targetModel: String
    ) {
        self.id = id
        self.name = name
        self.enabled = enabled
        self.matchKeywords = matchKeywords
        self.matchRegex = matchRegex
        self.minTokenEstimate = minTokenEstimate
        self.maxTokenEstimate = maxTokenEstimate
        self.matchWorkspaceIds = matchWorkspaceIds
        self.targetProvider = targetProvider
        self.targetModel = targetModel
    }

    /// Returns `true` when every configured condition matches the prompt.
    public func matches(prompt: String, workspaceId: String, tokenEstimate: Int) -> Bool {
        guard enabled, !targetProvider.isEmpty, !targetModel.isEmpty else { return false }

        if let matchWorkspaceIds, !matchWorkspaceIds.contains(workspaceId) {
            return false
        }

        if let matchKeywords, !matchKeywords.isEmpty {
            let lowered = prompt.lowercased()
            let hit = matchKeywords.contains { keyword in
                !keyword.isEmpty && lowered.contains(keyword.lowercased())
            }
            if !hit { return false }
        }

        if let matchRegex, !matchRegex.isEmpty {
            guard let regex = try? NSRegularExpression(pattern: matchRegex, options: [.caseInsensitive]) else {
                return false
            }
            let range = NSRange(prompt.startIndex..<prompt.endIndex, in: prompt)
            if regex.firstMatch(in: prompt, options: [], range: range) == nil {
                return false
            }
        }

        if let minTokenEstimate, tokenEstimate < minTokenEstimate { return false }
        if let maxTokenEstimate, tokenEstimate > maxTokenEstimate { return false }

        return true
    }
}

/// The provider/model chosen by a matching routing rule.
public struct ModelRoutingMatch: Sendable, Equatable {
    public let ruleName: String
    public let provider: String
    public let model: String

    public init(ruleName: String, provider: String, model: String) {
        self.ruleName = ruleName
        self.provider = provider
        self.model = model
    }
}

/// Evaluates routing rules in order and returns the first match.
public enum ModelRoutingEngine {
    public static func evaluate(
        rules: [ModelRoutingRule],
        prompt: String,
        workspaceId: String,
        conversationTokenEstimate: Int
    ) -> ModelRoutingMatch? {
        for rule in rules {
            guard rule.matches(
                prompt: prompt,
                workspaceId: workspaceId,
                tokenEstimate: conversationTokenEstimate
            ) else { continue }
            return ModelRoutingMatch(
                ruleName: rule.name,
                provider: rule.targetProvider,
                model: rule.targetModel
            )
        }
        return nil
    }
}

/// Loads and saves `~/.grizzyclaw/model_routing_rules.json`.
public enum ModelRoutingRulesStore {
    public static var fileURL: URL {
        GrizzyClawPaths.userDataDirectory.appendingPathComponent("model_routing_rules.json")
    }

    /// Reads the rules file. Returns an empty list when the file is missing or unreadable.
    public static func load() -> [ModelRoutingRule] {
        guard let data = try? Data(contentsOf: fileURL) else { return [] }
        guard let rules = try? JSONDecoder().decode([ModelRoutingRule].self, from: data) else { return [] }
        return rules
    }

    public static func save(_ rules: [ModelRoutingRule]) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(rules)
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try data.write(to: fileURL, options: .atomic)
    }
}
