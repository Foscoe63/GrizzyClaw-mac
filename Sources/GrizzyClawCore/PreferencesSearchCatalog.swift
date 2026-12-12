import Foundation

/// One settings search hit: jump to a Preferences tab and show the matching control label.
public struct PreferencesSearchHit: Equatable, Sendable, Identifiable, Hashable {
    public var tabIndex: Int
    public var tabTitle: String
    public var label: String

    public var id: String { "\(tabIndex)|\(label)" }

    public init(tabIndex: Int, tabTitle: String, label: String) {
        self.tabIndex = tabIndex
        self.tabTitle = tabTitle
        self.label = label
    }
}

/// Keyword index for Preferences tabs (parity with `PreferencesMainView` tab order).
public enum PreferencesSearchCatalog {
    public static let tabTitles: [String] = [
        "General", "LLM Providers", "Telegram", "WhatsApp",
        "Appearance", "Daemon", "Prompts_Rules", "ClawHub",
        "MCP Servers", "Swarm Setup", "Security", "Integrations",
        "Orchestrator", "Local Models", "Allowed Directories", "Google",
    ]

    /// (tabIndex, display label, searchable tokens).
    public static let entries: [(Int, String, [String])] = [
        (0, "App Name", ["app", "name", "title"]),
        (0, "Debug Mode", ["debug", "logging"]),
        (0, "Default Provider", ["provider", "llm", "ollama", "mlx", "openai", "anthropic", "lmstudio", "gemini", "azure", "bedrock", "xai", "deepseek"]),
        (0, "Max Context", ["context", "tokens", "window"]),
        (0, "Log Level", ["log", "logging", "debug"]),
        (0, "Max tool-use rounds", ["tools", "agent", "iterations"]),
        (0, "Memory retrieval limit", ["memory", "recall"]),
        (0, "Embedding model", ["embedding", "vec_memory", "semantic", "nomic"]),
        (0, "Hide Dock icon", ["dock", "menu bar", "tray", "accessory"]),
        (0, "Data folder", ["application support", "home", "grizzyclaw"]),
        (0, "Agent reflection", ["tools", "continue", "reflection"]),
        (0, "PLAN before tools", ["plan", "agent"]),
        (0, "Tool result max chars", ["tools", "truncate"]),
        (0, "Retry on tool failure", ["retry", "tools"]),
        (0, "Max session messages", ["session", "history", "trim"]),
        (1, "Ollama", ["ollama", "local", "url", "llama"]),
        (1, "LM Studio", ["lmstudio", "lm studio", "local", "v1"]),
        (1, "MLX (on-device)", ["mlx", "on-device", "apple silicon", "huggingface", "download", "weights"]),
        (1, "oMLX / vMLX", ["omlx", "vmlx", "mlx server"]),
        (1, "OpenAI", ["openai", "api key", "gpt"]),
        (1, "Anthropic", ["anthropic", "claude", "api key", "prompt caching"]),
        (1, "Google Gemini", ["gemini", "google"]),
        (1, "Azure OpenAI", ["azure", "openai"]),
        (1, "Amazon Bedrock", ["bedrock", "aws", "sigv4", "region", "iam", "converse"]),
        (7, "Skill marketplace URL", ["marketplace", "skills", "ratings", "clawhub", "token", "install"]),
        (1, "xAI / Grok", ["xai", "grok"]),
        (1, "DeepSeek", ["deepseek"]),
        (1, "OpenRouter", ["openrouter"]),
        (1, "Cursor", ["cursor"]),
        (1, "OpenCode Zen", ["opencode", "zen"]),
        (1, "Custom Provider", ["custom", "base url"]),
        (2, "Telegram Bot Token", ["telegram", "bot", "token", "webhook"]),
        (3, "WhatsApp session", ["whatsapp", "session"]),
        (4, "Color Theme", ["theme", "dark", "light", "neon", "appearance"]),
        (4, "Font Family", ["font", "typography", "sf pro"]),
        (4, "Font Size", ["font", "size", "typography"]),
        (4, "Compact Mode", ["compact", "density", "ui"]),
        (5, "Background Daemon", ["daemon", "gateway", "websocket", "webchat", "start", "stop"]),
        (5, "Auto-start daemon", ["daemon", "launch", "autostart"]),
        (6, "System Prompt", ["prompt", "system", "rules", "tone"]),
        (6, "Morning Brief", ["brief", "morning", "memory"]),
        (7, "ClawHub Skills", ["clawhub", "skills", "marketplace", "editor", "rating"]),
        (8, "MCP Servers", ["mcp", "tools", "bonjour", "server"]),
        (9, "Swarm Setup", ["swarm", "multi-agent", "specialist"]),
        (10, "Secret / JWT keys", ["secret", "jwt", "security", "keys"]),
        (10, "Shell commands", ["shell", "exec", "sandbox", "approval"]),
        (10, "Privacy Filter", ["privacy", "pii", "redact"]),
        (11, "Gateway Auth Token", ["gateway", "auth", "token", "queue"]),
        (11, "Transcription", ["transcription", "speech", "microphone", "voice"]),
        (11, "ElevenLabs / TTS", ["tts", "elevenlabs", "voice", "speak"]),
        (11, "Gmail Pub/Sub", ["gmail", "pubsub"]),
        (11, "Automation Triggers", ["triggers", "webhook", "schedule"]),
        (12, "Orchestrator", ["orchestrator", "default agent", "persona", "delegate", "spawn", "handoff", "ram"]),
        (12, "Identity", ["name", "system prompt", "persona"]),
        (12, "Generation", ["temperature", "max tokens", "orchestrator"]),
        (12, "Delegation", ["spawn", "subagent", "allow-list", "workspaces", "budgets"]),
        (12, "Local Handoff & RAM Safety", ["ram", "handoff", "coexistence", "memory safety"]),
        (13, "Local Models", ["local", "models", "mlx", "on-device", "apple silicon", "weights", "huggingface", "catalog", "ram", "server", "ollama", "lmstudio", "download"]),
        (13, "MLX Server", ["mlx", "server", "openai", "ollama", "api", "port", "1337", "streaming", "inference"]),
        (13, "RAM Feasibility", ["ram", "gpu", "budget", "compatibility", "runs well", "tight", "feasible"]),
        (15, "Google", ["google", "gmail", "calendar", "email", "oauth", "mail", "events", "sign", "account"]),
        (14, "Allowed Directories", ["allowed", "directories", "directory", "folder", "folders", "paths", "filesystem", "read", "write", "sandbox", "permissions", "access", "storage"]),
        (14, "Agent File Access", ["file", "agent", "read", "write", "edit", "save", "documents", "downloads", "desktop", "security", "boundaries"]),
    ]

    public static func hits(query: String) -> [PreferencesSearchHit] {
        let needle = normalized(query)
        guard !needle.isEmpty else { return [] }
        var out: [PreferencesSearchHit] = []
        for (index, label, keywords) in entries {
            let haystacks = [tabTitle(index), label] + keywords
            if haystacks.contains(where: { normalized($0).contains(needle) }) {
                out.append(PreferencesSearchHit(tabIndex: index, tabTitle: tabTitle(index), label: label))
            }
        }
        return out
    }

    public static func matchingTabIndexes(query: String) -> Set<Int> {
        Set(hits(query: query).map(\.tabIndex))
    }

    public static func tabTitle(_ index: Int) -> String {
        guard tabTitles.indices.contains(index) else { return "Tab \(index)" }
        return tabTitles[index]
    }

    private static func normalized(_ s: String) -> String {
        s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}
