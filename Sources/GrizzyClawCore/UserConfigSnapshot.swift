import Foundation
import Yams

/// Subset of Python `Settings` / `~/.grizzyclaw/config.yaml` used by the Swift app for display and future LLM routing.
/// Keys match YAML snake_case from `grizzyclaw.config.Settings`.
public struct UserConfigSnapshot: Sendable, Equatable {
    public var configPathDisplay: String
    public var fileMissing: Bool

    public var appName: String
    public var debug: Bool
    public var theme: String
    public var fontFamily: String
    public var fontSize: Int
    public var compactMode: Bool

    public var defaultLlmProvider: String
    public var defaultModel: String
    public var maxTokens: Int
    public var maxSessionMessages: Int
    public var maxContextLength: Int
    /// Max memory facts injected into chat prompts (`memory_retrieval_limit`).
    public var memoryRetrievalLimit: Int
    /// Embedding provider id (`embedding_provider`: ollama, openai, lmstudio, custom). Empty = infer from default LLM.
    public var embeddingProvider: String
    /// Embedding model id (`embedding_model`). Empty = semantic memory search off.
    public var embeddingModel: String
    /// Optional embeddings base URL (`embedding_url`). Empty = provider default.
    public var embeddingUrl: String

    public var ollamaUrl: String
    public var ollamaModel: String
    public var lmstudioUrl: String
    /// User-configurable fallback base URL for LM Studio OpenAI-compat (`lmstudio_url_default` in `config.yaml`).
    /// Used when `lmstudio_url` is unset; empty falls back to the built-in `http://localhost:1234/v1`.
    public var lmstudioUrlDefault: String
    /// Native LM Studio v1 REST base (no `/api` or `/v1` suffix); from `lmstudio_v1_url` in `config.yaml`.
    public var lmstudioV1Url: String
    public var lmstudioModel: String
    /// OpenAI-compatible base for [oMLX](https://github.com/jundot/omlx) (default `http://localhost:8000/v1`).
    public var omlxUrl: String
    /// Model id as advertised by the oMLX server (`GET /v1/models`).
    public var omlxModel: String
    /// OpenAI-compatible base for [vMLX](https://github.com/jjang-ai/vmlx) (default `http://localhost:8000/v1`).
    public var vmlxUrl: String
    /// Model id as advertised by the vMLX server (`GET /v1/models`; often `local`).
    public var vmlxModel: String
    /// Hugging Face repo id for bundled MLX (e.g. `mlx-community/Llama-3.2-3B-Instruct-4bit`).
    public var mlxModel: String
    /// Revision / branch for MLX hub downloads (default `main`).
    public var mlxRevision: String
    /// Optional absolute path for Hugging Face hub cache root (MLX). Empty = default `~/.grizzyclaw/mlx_models` (`mlx_models_directory` in config.yaml).
    public var mlxModelsDirectory: String
    public var openaiModel: String
    public var anthropicModel: String
    /// Display / picker id for the OpenAI-compatible custom provider (`custom_provider_name`).
    public var customProviderName: String
    /// Base URL for the custom OpenAI-compatible provider (`custom_provider_url`). Empty = not configured.
    public var customProviderUrl: String
    /// Default model id for the custom provider (`custom_provider_model`).
    public var customProviderModel: String
    public var mcpServersFile: String
    /// Optional path to `skill_marketplace.json`; empty = use `~/.grizzyclaw/skill_marketplace.json` or built-in defaults (Python `skill_marketplace_path`).
    public var skillMarketplacePath: String
    /// Optional remote marketplace catalog URL (`skill_marketplace_url`) — JSON array with optional ratings.
    public var skillMarketplaceUrl: String
    /// AWS region for Bedrock OpenAI-compat / SigV4 (`bedrock_region`). Empty = `us-east-1` when keys are set.
    public var bedrockRegion: String
    /// Global ClawHub defaults used when a workspace/agent does not override `enabled_skills`.
    public var enabledSkills: [String]
    /// Whitelisted directories accessible by agents for reading/writing files (`allowed_directories` in config.yaml).
    public var allowedDirectories: [String]

    /// Whether non-empty API key strings appear in YAML (never expose raw secrets in UI).
    public var hasOpenaiApiKey: Bool
    public var hasAnthropicApiKey: Bool
    public var hasOpenrouterApiKey: Bool

    /// When false, chat history is not written to `~/.grizzyclaw/sessions/` (Python `session_persistence`).
    public var sessionPersistence: Bool

    /// Hard timeout (seconds) for one scheduled task run; `0` disables (`scheduled_task_run_timeout_seconds` in config.yaml).
    public var scheduledTaskRunTimeoutSeconds: Int

    /// Start built-in gateway daemon at app launch when true (`auto_start_native_daemon_at_launch`).
    public var autoStartNativeDaemonAtLaunch: Bool

    /// Optional gateway WebSocket auth for `sessions_send` (`gateway_auth_token` in `config.yaml`; Python `Settings.gateway_auth_token`).
    public var gatewayAuthToken: String?

    /// Privacy filter toggle (`privacy_filter_enabled`).
    public var privacyFilterEnabled: Bool
    /// Redact before cloud sends (`privacy_filter_redact_before_cloud_send`).
    public var privacyFilterRedactBeforeCloudSend: Bool
    /// Fail closed when high-confidence critical PII is detected.
    public var privacyFilterFailClosed: Bool

    /// When true, `mac-shell.execute_command` skips approval for read-only commands (`exec_safe_commands_skip_approval`).
    public var execSafeCommandsSkipApproval: Bool

    /// Anthropic prompt caching (`anthropic_prompt_caching`) — system text sent as ephemeral cache_control.
    public var anthropicPromptCaching: Bool

    /// Provider ids hidden from the chat model selector (`llm_providers_disabled`).
    public var llmProvidersDisabled: [String]
    /// Legacy `lmstudio_v1_enabled` — native LM Studio v1 stays off unless this is true.
    public var lmstudioV1Enabled: Bool

    public func isLlmProviderEnabled(_ providerId: String) -> Bool {
        LLMProviderAvailability.isEnabled(
            providerId,
            disabled: Set(llmProvidersDisabled.map(LLMProviderAvailability.canonicalize)),
            lmstudioV1LegacyEnabled: lmstudioV1Enabled,
            customProviderName: customProviderName
        )
    }

    /// Default directories allowed when none are explicitly configured in config.yaml.
    public static var defaultAllowedDirectories: [String] {
        let docs = (("~/Documents" as NSString).expandingTildeInPath)
        let downloads = (("~/Downloads" as NSString).expandingTildeInPath)
        let desktop = (("~/Desktop" as NSString).expandingTildeInPath)
        let dataDir = GrizzyClawPaths.userDataDirectory.path
        return [docs, downloads, desktop, dataDir]
    }

    /// Effective list of allowed directories (falls back to defaults if empty).
    public var resolvedAllowedDirectories: [String] {
        if !allowedDirectories.isEmpty {
            return allowedDirectories
        }
        return Self.defaultAllowedDirectories
    }

    public static let empty = UserConfigSnapshot(
        configPathDisplay: "",
        fileMissing: false,
        appName: "GrizzyClaw",
        debug: false,
        theme: "Light",
        fontFamily: "System Default",
        fontSize: 13,
        compactMode: false,
        defaultLlmProvider: "ollama",
        defaultModel: "llama3.2",
        maxTokens: 2000,
        maxSessionMessages: 20,
        maxContextLength: 4000,
        memoryRetrievalLimit: 10,
        embeddingProvider: "",
        embeddingModel: "",
        embeddingUrl: "",
        ollamaUrl: "http://localhost:11434",
        ollamaModel: "llama3.2",
        lmstudioUrl: "http://localhost:1234/v1",
        lmstudioUrlDefault: "http://localhost:1234/v1",
        lmstudioV1Url: "http://localhost:1234",
        lmstudioModel: "local-model",
        omlxUrl: "http://localhost:8000/v1",
        omlxModel: "",
        vmlxUrl: "http://localhost:8000/v1",
        vmlxModel: "local",
        mlxModel: "mlx-community/Llama-3.2-3B-Instruct-4bit",
        mlxRevision: "main",
        mlxModelsDirectory: "",
        openaiModel: "gpt-4o",
        anthropicModel: "claude-sonnet-4-5-20250929",
        customProviderName: "custom",
        customProviderUrl: "",
        customProviderModel: "",
        mcpServersFile: "~/.grizzyclaw/grizzyclaw.json",
        skillMarketplacePath: "",
        skillMarketplaceUrl: "",
        bedrockRegion: "",
        enabledSkills: [],
        allowedDirectories: [],
        hasOpenaiApiKey: false,
        hasAnthropicApiKey: false,
        hasOpenrouterApiKey: false,
        sessionPersistence: true,
        scheduledTaskRunTimeoutSeconds: 300,
        autoStartNativeDaemonAtLaunch: false,
        gatewayAuthToken: nil,
        privacyFilterEnabled: true,
        privacyFilterRedactBeforeCloudSend: true,
        privacyFilterFailClosed: true,
        execSafeCommandsSkipApproval: true,
        anthropicPromptCaching: false,
        llmProvidersDisabled: [],
        lmstudioV1Enabled: false
    )

    /// Defaults with `fileMissing == true` (no `config.yaml` on disk yet).
    public static func missingFile(at url: URL) -> UserConfigSnapshot {
        let e = UserConfigSnapshot.empty
        return UserConfigSnapshot(
            configPathDisplay: url.path,
            fileMissing: true,
            appName: e.appName,
            debug: e.debug,
            theme: e.theme,
            fontFamily: e.fontFamily,
            fontSize: e.fontSize,
            compactMode: e.compactMode,
            defaultLlmProvider: e.defaultLlmProvider,
            defaultModel: e.defaultModel,
            maxTokens: e.maxTokens,
            maxSessionMessages: e.maxSessionMessages,
            maxContextLength: e.maxContextLength,
            memoryRetrievalLimit: e.memoryRetrievalLimit,
            embeddingProvider: e.embeddingProvider,
            embeddingModel: e.embeddingModel,
            embeddingUrl: e.embeddingUrl,
            ollamaUrl: e.ollamaUrl,
            ollamaModel: e.ollamaModel,
            lmstudioUrl: e.lmstudioUrl,
            lmstudioUrlDefault: e.lmstudioUrlDefault,
            lmstudioV1Url: e.lmstudioV1Url,
            lmstudioModel: e.lmstudioModel,
            omlxUrl: e.omlxUrl,
            omlxModel: e.omlxModel,
            vmlxUrl: e.vmlxUrl,
            vmlxModel: e.vmlxModel,
            mlxModel: e.mlxModel,
            mlxRevision: e.mlxRevision,
            mlxModelsDirectory: e.mlxModelsDirectory,
            openaiModel: e.openaiModel,
            anthropicModel: e.anthropicModel,
            customProviderName: e.customProviderName,
            customProviderUrl: e.customProviderUrl,
            customProviderModel: e.customProviderModel,
            mcpServersFile: e.mcpServersFile,
            skillMarketplacePath: e.skillMarketplacePath,
            skillMarketplaceUrl: e.skillMarketplaceUrl,
            bedrockRegion: e.bedrockRegion,
            enabledSkills: e.enabledSkills,
            allowedDirectories: e.allowedDirectories,
            hasOpenaiApiKey: false,
            hasAnthropicApiKey: false,
            hasOpenrouterApiKey: false,
            sessionPersistence: e.sessionPersistence,
            scheduledTaskRunTimeoutSeconds: e.scheduledTaskRunTimeoutSeconds,
            autoStartNativeDaemonAtLaunch: e.autoStartNativeDaemonAtLaunch,
            gatewayAuthToken: nil,
            privacyFilterEnabled: true,
            privacyFilterRedactBeforeCloudSend: true,
            privacyFilterFailClosed: true,
            execSafeCommandsSkipApproval: e.execSafeCommandsSkipApproval,
            anthropicPromptCaching: e.anthropicPromptCaching,
            llmProvidersDisabled: e.llmProvidersDisabled,
            lmstudioV1Enabled: e.lmstudioV1Enabled
        )
    }

    public init(
        configPathDisplay: String,
        fileMissing: Bool,
        appName: String,
        debug: Bool,
        theme: String,
        fontFamily: String,
        fontSize: Int,
        compactMode: Bool,
        defaultLlmProvider: String,
        defaultModel: String,
        maxTokens: Int,
        maxSessionMessages: Int,
        maxContextLength: Int,
        memoryRetrievalLimit: Int,
        embeddingProvider: String = "",
        embeddingModel: String = "",
        embeddingUrl: String = "",
        ollamaUrl: String,
        ollamaModel: String,
        lmstudioUrl: String,
        lmstudioUrlDefault: String,
        lmstudioV1Url: String,
        lmstudioModel: String,
        omlxUrl: String,
        omlxModel: String,
        vmlxUrl: String,
        vmlxModel: String,
        mlxModel: String,
        mlxRevision: String,
        mlxModelsDirectory: String,
        openaiModel: String,
        anthropicModel: String,
        customProviderName: String,
        customProviderUrl: String,
        customProviderModel: String,
        mcpServersFile: String,
        skillMarketplacePath: String,
        skillMarketplaceUrl: String = "",
        bedrockRegion: String = "",
        enabledSkills: [String],
        allowedDirectories: [String] = [],
        hasOpenaiApiKey: Bool,
        hasAnthropicApiKey: Bool,
        hasOpenrouterApiKey: Bool,
        sessionPersistence: Bool,
        scheduledTaskRunTimeoutSeconds: Int,
        autoStartNativeDaemonAtLaunch: Bool,
        gatewayAuthToken: String?,
        privacyFilterEnabled: Bool,
        privacyFilterRedactBeforeCloudSend: Bool,
        privacyFilterFailClosed: Bool,
        execSafeCommandsSkipApproval: Bool,
        anthropicPromptCaching: Bool = false,
        llmProvidersDisabled: [String] = [],
        lmstudioV1Enabled: Bool = false
    ) {
        self.configPathDisplay = configPathDisplay
        self.fileMissing = fileMissing
        self.appName = appName
        self.debug = debug
        self.theme = theme
        self.fontFamily = fontFamily
        self.fontSize = fontSize
        self.compactMode = compactMode
        self.defaultLlmProvider = defaultLlmProvider
        self.defaultModel = defaultModel
        self.maxTokens = maxTokens
        self.maxSessionMessages = maxSessionMessages
        self.maxContextLength = maxContextLength
        self.memoryRetrievalLimit = memoryRetrievalLimit
        self.embeddingProvider = embeddingProvider
        self.embeddingModel = embeddingModel
        self.embeddingUrl = embeddingUrl
        self.ollamaUrl = ollamaUrl
        self.ollamaModel = ollamaModel
        self.lmstudioUrl = lmstudioUrl
        self.lmstudioUrlDefault = lmstudioUrlDefault
        self.lmstudioV1Url = lmstudioV1Url
        self.lmstudioModel = lmstudioModel
        self.omlxUrl = omlxUrl
        self.omlxModel = omlxModel
        self.vmlxUrl = vmlxUrl
        self.vmlxModel = vmlxModel
        self.mlxModel = mlxModel
        self.mlxRevision = mlxRevision
        self.mlxModelsDirectory = mlxModelsDirectory
        self.openaiModel = openaiModel
        self.anthropicModel = anthropicModel
        self.customProviderName = customProviderName
        self.customProviderUrl = customProviderUrl
        self.customProviderModel = customProviderModel
        self.mcpServersFile = mcpServersFile
        self.skillMarketplacePath = skillMarketplacePath
        self.skillMarketplaceUrl = skillMarketplaceUrl
        self.bedrockRegion = bedrockRegion
        self.enabledSkills = enabledSkills
        self.allowedDirectories = allowedDirectories
        self.hasOpenaiApiKey = hasOpenaiApiKey
        self.hasAnthropicApiKey = hasAnthropicApiKey
        self.hasOpenrouterApiKey = hasOpenrouterApiKey
        self.sessionPersistence = sessionPersistence
        self.scheduledTaskRunTimeoutSeconds = scheduledTaskRunTimeoutSeconds
        self.autoStartNativeDaemonAtLaunch = autoStartNativeDaemonAtLaunch
        self.gatewayAuthToken = gatewayAuthToken
        self.privacyFilterEnabled = privacyFilterEnabled
        self.privacyFilterRedactBeforeCloudSend = privacyFilterRedactBeforeCloudSend
        self.privacyFilterFailClosed = privacyFilterFailClosed
        self.execSafeCommandsSkipApproval = execSafeCommandsSkipApproval
        self.anthropicPromptCaching = anthropicPromptCaching
        self.llmProvidersDisabled = llmProvidersDisabled.map(LLMProviderAvailability.canonicalize)
        self.lmstudioV1Enabled = lmstudioV1Enabled
    }

    /// Parse YAML-loaded dictionary (same keys as Python `Settings` / `yaml.safe_load`).
    public init(parsing dict: [String: Any], configPath: URL) {
        func str(_ k: String, _ d: String) -> String {
            Self.coerceString(dict[k], default: d)
        }
        func int(_ k: String, _ d: Int) -> Int {
            Self.coerceInt(dict[k], default: d)
        }
        func bool(_ k: String, _ d: Bool) -> Bool {
            Self.coerceBool(dict[k], default: d)
        }
        func hasSecret(_ k: String) -> Bool {
            guard let v = dict[k] else { return false }
            if v is NSNull { return false }
            let s = Self.coerceString(v, default: "").trimmingCharacters(in: .whitespacesAndNewlines)
            return !s.isEmpty
        }
        func optionalSecret(_ k: String) -> String? {
            guard let v = dict[k], !(v is NSNull) else { return nil }
            let s = Self.coerceString(v, default: "").trimmingCharacters(in: .whitespacesAndNewlines)
            return s.isEmpty ? nil : s
        }

        var provider = str("default_llm_provider", "ollama")
        if provider == "opencode" {
            provider = "opencode_zen"
        }

        self.init(
            configPathDisplay: configPath.path,
            fileMissing: false,
            appName: str("app_name", "GrizzyClaw"),
            debug: bool("debug", false),
            theme: str("theme", "Light"),
            fontFamily: str("font_family", "System Default"),
            fontSize: int("font_size", 13),
            compactMode: bool("compact_mode", false),
            defaultLlmProvider: provider,
            defaultModel: str("default_model", "llama3.2"),
            maxTokens: int("max_tokens", 2000),
            maxSessionMessages: int("max_session_messages", 20),
            maxContextLength: int("max_context_length", 4000),
            memoryRetrievalLimit: max(1, int("memory_retrieval_limit", 10)),
            embeddingProvider: str("embedding_provider", ""),
            embeddingModel: str("embedding_model", ""),
            embeddingUrl: str("embedding_url", ""),
            ollamaUrl: str("ollama_url", "http://localhost:11434"),
            ollamaModel: str("ollama_model", "llama3.2"),
            lmstudioUrl: str("lmstudio_url", "http://localhost:1234/v1"),
            lmstudioUrlDefault: str("lmstudio_url_default", "http://localhost:1234/v1"),
            lmstudioV1Url: str("lmstudio_v1_url", "http://localhost:1234"),
            lmstudioModel: str("lmstudio_model", "local-model"),
            omlxUrl: str("omlx_url", "http://localhost:8000/v1"),
            omlxModel: str("omlx_model", ""),
            vmlxUrl: str("vmlx_url", "http://localhost:8000/v1"),
            vmlxModel: str("vmlx_model", "local"),
            mlxModel: str("mlx_model", "mlx-community/Llama-3.2-3B-Instruct-4bit"),
            mlxRevision: str("mlx_revision", "main"),
            mlxModelsDirectory: str("mlx_models_directory", ""),
            openaiModel: str("openai_model", "gpt-4o"),
            anthropicModel: str("anthropic_model", "claude-sonnet-4-5-20250929"),
            customProviderName: {
                let n = str("custom_provider_name", "custom").trimmingCharacters(in: .whitespacesAndNewlines)
                return n.isEmpty ? "custom" : n
            }(),
            customProviderUrl: str("custom_provider_url", ""),
            customProviderModel: str("custom_provider_model", ""),
            mcpServersFile: str("mcp_servers_file", "~/.grizzyclaw/grizzyclaw.json"),
            skillMarketplacePath: str("skill_marketplace_path", ""),
            skillMarketplaceUrl: str("skill_marketplace_url", ""),
            bedrockRegion: str("bedrock_region", ""),
            enabledSkills: Self.coerceStringArray(dict["enabled_skills"]),
            allowedDirectories: Self.coerceStringArray(dict["allowed_directories"]),
            hasOpenaiApiKey: hasSecret("openai_api_key"),
            hasAnthropicApiKey: hasSecret("anthropic_api_key"),
            hasOpenrouterApiKey: hasSecret("openrouter_api_key"),
            sessionPersistence: bool("session_persistence", true),
            scheduledTaskRunTimeoutSeconds: int("scheduled_task_run_timeout_seconds", 300),
            autoStartNativeDaemonAtLaunch: bool("auto_start_native_daemon_at_launch", false),
            gatewayAuthToken: optionalSecret("gateway_auth_token"),
            privacyFilterEnabled: bool("privacy_filter_enabled", true),
            privacyFilterRedactBeforeCloudSend: bool("privacy_filter_redact_before_cloud_send", true),
            privacyFilterFailClosed: bool("privacy_filter_fail_closed", true),
            execSafeCommandsSkipApproval: bool("exec_safe_commands_skip_approval", true),
            anthropicPromptCaching: bool("anthropic_prompt_caching", false),
            llmProvidersDisabled: Array(LLMProviderAvailability.parseDisabled(dict[LLMProviderAvailability.yamlKey])),
            lmstudioV1Enabled: bool("lmstudio_v1_enabled", false)
        )
    }

    /// Picker / routing id for the custom OpenAI-compatible provider (`custom` when the name is blank).
    public var effectiveCustomProviderId: String {
        let n = customProviderName.trimmingCharacters(in: .whitespacesAndNewlines)
        return n.isEmpty ? "custom" : n
    }

    /// Whether Preferences has a non-empty custom provider base URL.
    public var hasCustomProviderConfigured: Bool {
        !customProviderUrl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public static func loadFromDisk(url: URL = GrizzyClawPaths.configYAML) -> UserConfigSnapshot? {
        guard FileManager.default.fileExists(atPath: url.path),
              let text = try? String(contentsOf: url, encoding: .utf8),
              let parsed = try? Yams.load(yaml: text) as? [String: Any]
        else { return nil }
        return UserConfigSnapshot(parsing: parsed, configPath: url)
    }

    internal static func coerceString(_ v: Any?, default d: String) -> String {
        guard let v else { return d }
        if v is NSNull { return d }
        if let s = v as? String { return s }
        if let n = v as? Int { return String(n) }
        if let n = v as? Double { return String(n) }
        if let b = v as? Bool { return b ? "true" : "false" }
        return d
    }

    internal static func coerceInt(_ v: Any?, default d: Int) -> Int {
        guard let v else { return d }
        if let i = v as? Int { return i }
        if let dbl = v as? Double { return Int(dbl) }
        if let s = v as? String, let i = Int(s) { return i }
        return d
    }

    internal static func coerceBool(_ v: Any?, default d: Bool) -> Bool {
        guard let v else { return d }
        if let b = v as? Bool { return b }
        if let i = v as? Int { return i != 0 }
        if let s = v as? String {
            let t = s.lowercased()
            if ["1", "true", "yes"].contains(t) { return true }
            if ["0", "false", "no"].contains(t) { return false }
        }
        return d
    }

    internal static func coerceDouble(_ v: Any?, default d: Double) -> Double {
        guard let v else { return d }
        if v is NSNull { return d }
        if let x = v as? Double { return x }
        if let x = v as? Int { return Double(x) }
        if let s = v as? String, let x = Double(s) { return x }
        return d
    }

    internal static func coerceStringArray(_ v: Any?) -> [String] {
        if let items = v as? [Any] {
            return items.compactMap {
                let s = Self.coerceString($0, default: "").trimmingCharacters(in: .whitespacesAndNewlines)
                return s.isEmpty ? nil : s
            }
        }
        let single = Self.coerceString(v, default: "").trimmingCharacters(in: .whitespacesAndNewlines)
        return single.isEmpty ? [] : [single]
    }
}
