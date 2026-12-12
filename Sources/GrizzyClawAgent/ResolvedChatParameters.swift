import Foundation
import GrizzyClawCore

public enum ChatResolutionError: LocalizedError, Sendable {
    case unsupportedProvider(String)
    case missingAPIKey(provider: String)
    case invalidURL(String)
    case workspaceRequired
    /// Bundled MLX inference is only available on Apple silicon builds.
    case mlxRequiresAppleSilicon
    /// `llm_model` / `mlx_model` must name a Hugging Face repo id (e.g. `mlx-community/...`).
    case mlxModelIdRequired

    public var errorDescription: String? {
        switch self {
        case .unsupportedProvider(let p):
            return "Provider \"\(p)\" is not supported by the macOS client yet. Supported: ollama, lmstudio, lmstudio_v1, omlx, vmlx, mlx, openai, openrouter, opencode_zen, cursor, custom, anthropic, gemini, azure, bedrock, xai, deepseek."
        case .missingAPIKey(let provider):
            return "No API key configured for provider \"\(provider)\" in workspace config or the GrizzyClaw data folder."
        case .invalidURL(let s):
            return "Invalid URL: \(s)"
        case .workspaceRequired:
            return "Select a workspace in the Workspaces tab before chatting."
        case .mlxRequiresAppleSilicon:
            return "Bundled MLX inference requires an Apple silicon Mac (arm64 build)."
        case .mlxModelIdRequired:
            return "Set llm_model (workspace) or mlx_model in Settings to a Hugging Face model id, e.g. mlx-community/Llama-3.2-3B-Instruct-4bit."
        }
    }

    public var recoverySuggestion: String? {
        switch self {
        case .unsupportedProvider:
            return "Set llm_provider on the workspace (Workspaces → Edit) or default_llm_provider in Settings, then reload Config."
        case .missingAPIKey(let provider):
            return Self.apiKeyHint(for: provider)
        case .mlxRequiresAppleSilicon:
            return "Use an HTTP provider (Ollama, LM Studio, cloud) on Intel Macs, or run an arm64 build on Apple silicon."
        case .mlxModelIdRequired:
            return "Pick an MLX model from the Hugging Face mlx-community org or another compatible repo; the first run downloads weights into the app MLX models folder."
        case .invalidURL(let s):
            if s.contains("cursor_url") {
                return "Set cursor_url (and cursor_api_key) in Settings. Reload Config, then try again."
            }
            if s.contains("custom_provider_url") {
                return "Set custom_provider_url in Settings → LLM Providers → Custom Provider (or a workspace override)."
            }
            if s.contains("omlx_url") {
                return "Set omlx_url in Settings or the workspace (default http://localhost:8000/v1). For another Mac on your LAN use http://<ip>:<port>/v1; the server must listen on 0.0.0.0."
            }
            if s.contains("vmlx_url") {
                return "Set vmlx_url in Settings or the workspace (default http://localhost:8000/v1). For another Mac on your LAN use http://<ip>:<port>/v1; run `vmlx serve --host 0.0.0.0` on that machine."
            }
            return "Check URLs in workspace config and Settings."
        case .workspaceRequired:
            return "Open the Workspaces tab, select a row, then return to Chat."
        }
    }

    private static func apiKeyHint(for provider: String) -> String {
        let key: String
        switch provider {
        case "openai": key = "openai_api_key"
        case "openrouter": key = "openrouter_api_key"
        case "opencode_zen": key = "opencode_zen_api_key"
        case "cursor": key = "cursor_api_key"
        case "lmstudio": key = "lmstudio_api_key (optional for local)"
        case "anthropic": key = "anthropic_api_key"
        case "gemini", "google": key = "gemini_api_key"
        case "azure", "azure_openai": key = "azure_openai_api_key"
        case "bedrock", "amazon_bedrock":
            key = "bedrock_api_key (or aws_access_key_id + aws_secret_access_key + bedrock_region)"
        case "xai", "grok": key = "xai_api_key"
        case "deepseek": key = "deepseek_api_key"
        case "lmstudio_v1": key = "lmstudio_v1_api_key (optional for local)"
        case "omlx": key = "omlx_api_key (optional for local)"
        case "vmlx": key = "vmlx_api_key (optional for local)"
        default: key = "\(provider)_api_key"
        }
        return "Add \(key) in Settings (or the app data folder), reload Config, then retry."
    }
}

/// Enough information to POST to an OpenAI-compatible `/v1/chat/completions` (or vendor equivalent).
public struct ResolvedChatParameters: Sendable {
    public let providerId: String
    public let chatCompletionsURL: URL
    public let apiKey: String?
    public let model: String
    public let temperature: Double
    public let maxTokens: Int?
    public let frequencyPenalty: Double?
    public let systemPrompt: String
    public let extraHeaders: [String: String]
    public let awsSigV4: AWSSigV4Credentials?

    public init(
        providerId: String,
        chatCompletionsURL: URL,
        apiKey: String?,
        model: String,
        temperature: Double,
        maxTokens: Int?,
        frequencyPenalty: Double?,
        systemPrompt: String,
        extraHeaders: [String: String] = [:],
        awsSigV4: AWSSigV4Credentials? = nil
    ) {
        self.providerId = providerId
        self.chatCompletionsURL = chatCompletionsURL
        self.apiKey = apiKey
        self.model = model
        self.temperature = temperature
        self.maxTokens = maxTokens
        self.frequencyPenalty = frequencyPenalty
        self.systemPrompt = systemPrompt
        self.extraHeaders = extraHeaders
        self.awsSigV4 = awsSigV4
    }
}

/// Parameters for bundled on-device MLX generation (mlx-swift-lm + Hugging Face Hub downloads).
public struct MLXStreamParameters: Sendable {
    public var providerId: String
    /// Hugging Face model repo id (e.g. `mlx-community/Llama-3.2-3B-Instruct-4bit`).
    public var modelId: String
    public var revision: String
    public var temperature: Double
    public var maxOutputTokens: Int?
    public var systemPrompt: String
    /// Root directory for Hub downloads (typically `~/.grizzyclaw/mlx_models`).
    public var downloadBaseDirectory: URL

    public init(
        providerId: String,
        modelId: String,
        revision: String,
        temperature: Double,
        maxOutputTokens: Int?,
        systemPrompt: String,
        downloadBaseDirectory: URL
    ) {
        self.providerId = providerId
        self.modelId = modelId
        self.revision = revision
        self.temperature = temperature
        self.maxOutputTokens = maxOutputTokens
        self.systemPrompt = systemPrompt
        self.downloadBaseDirectory = downloadBaseDirectory
    }
}

/// Bedrock Runtime ConverseStream (IAM SigV4 or Bearer API key).
public struct BedrockConverseParameters: Sendable {
    public let providerId: String
    public let region: String
    public let modelId: String
    public let apiKey: String?
    public let awsSigV4: AWSSigV4Credentials?
    public let temperature: Double
    public let maxTokens: Int?
    public let systemPrompt: String

    public init(
        providerId: String = "bedrock",
        region: String,
        modelId: String,
        apiKey: String?,
        awsSigV4: AWSSigV4Credentials?,
        temperature: Double,
        maxTokens: Int?,
        systemPrompt: String
    ) {
        self.providerId = providerId
        self.region = region
        self.modelId = modelId
        self.apiKey = apiKey
        self.awsSigV4 = awsSigV4
        self.temperature = temperature
        self.maxTokens = maxTokens
        self.systemPrompt = systemPrompt
    }

    public var converseStreamURL: URL {
        BedrockConverseRequestBuilder.converseStreamURL(region: region, modelId: modelId)
            ?? URL(string: "https://bedrock-runtime.\(region).amazonaws.com/")!
    }
}

/// Resolved routing for the Chat tab: OpenAI-compatible, Anthropic Messages API, LM Studio native v1, Bedrock Converse, or bundled MLX.
public enum ResolvedLLMStreamRequest: Sendable {
    case openAICompatible(ResolvedChatParameters)
    case anthropic(AnthropicStreamParameters)
    case lmStudioV1(LMStudioV1StreamParameters)
    case bedrockConverse(BedrockConverseParameters)
    case mlx(MLXStreamParameters)

    public var providerId: String {
        switch self {
        case .openAICompatible(let p): return p.providerId
        case .anthropic(let p): return p.providerId
        case .lmStudioV1(let p): return p.providerId
        case .bedrockConverse(let p): return p.providerId
        case .mlx(let p): return p.providerId
        }
    }

    public var modelId: String {
        switch self {
        case .openAICompatible(let p): return p.model
        case .anthropic(let p): return p.model
        case .lmStudioV1(let p): return p.model
        case .bedrockConverse(let p): return p.modelId
        case .mlx(let p): return p.modelId
        }
    }
}

public enum ChatParameterResolver {
    /// Merges global `config.yaml`, secrets, and the active workspace `config` object (Python `WorkspaceConfig`).
    public static func resolve(
        user: UserConfigSnapshot,
        routing: RoutingExtras,
        secrets: UserConfigSecrets,
        workspace: WorkspaceRecord?,
        guiLlmOverride: GuiChatPreferences.LLM? = nil,
        systemPromptSuffix: String? = nil
    ) throws -> ResolvedLLMStreamRequest {
        guard let ws = workspace else {
            throw ChatResolutionError.workspaceRequired
        }

        let cfg = ws.config

        var provider = cfg?.string(forKey: "llm_provider") ?? user.defaultLlmProvider
        if let gp = guiLlmOverride?.provider?.trimmingCharacters(in: .whitespacesAndNewlines), !gp.isEmpty {
            provider = gp
        }
        if provider == "opencode" {
            provider = "opencode_zen"
        }

        let guiModel: String? = {
            guard let m = guiLlmOverride?.model?.trimmingCharacters(in: .whitespacesAndNewlines), !m.isEmpty else {
                return nil
            }
            return m
        }()

        func pickModel(_ workspaceModel: String?, _ fallback: String) -> String {
            if let g = guiModel { return g }
            if let w = workspaceModel?.trimmingCharacters(in: .whitespacesAndNewlines), !w.isEmpty { return w }
            return fallback
        }

        let orch = OrchestratorConfigurationStore.load()
        let temperature = cfg?.double(forKey: "temperature") ?? orch.temperature ?? 0.7
        let maxTok = cfg?.int(forKey: "max_tokens") ?? orch.maxTokens ?? user.maxTokens

        let baseSystemPrompt = cfg?.string(forKey: "system_prompt") ?? routing.systemPrompt
        let systemPrompt: String = {
            let suf = systemPromptSuffix?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !suf.isEmpty else { return baseSystemPrompt }
            let base = baseSystemPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
            if base.isEmpty { return suf }
            return base + "\n\n" + suf
        }()

        let rep = routing.llmRepetitionPenalty
        let freq: Double? = {
            let fp = max(0.0, min(2.0, rep - 1.0))
            return abs(fp) < 0.0001 ? nil : fp
        }()
        let lmStudioV1Repeat: Double? = {
            let clamped = max(1.0, min(2.0, rep))
            return abs(clamped - 1.0) < 0.0001 ? nil : clamped
        }()

        func pickKey(_ wsKey: String, _ global: String?) -> String? {
            if let s = cfg?.string(forKey: wsKey), !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return s
            }
            return global.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
        }

        func openAIParams(
            providerId: String,
            chatCompletionsURL: URL,
            apiKey: String?,
            model: String,
            extraHeaders: [String: String] = [:],
            awsSigV4: AWSSigV4Credentials? = nil
        ) -> ResolvedLLMStreamRequest {
            .openAICompatible(
                ResolvedChatParameters(
                    providerId: providerId,
                    chatCompletionsURL: chatCompletionsURL,
                    apiKey: apiKey,
                    model: model,
                    temperature: temperature,
                    maxTokens: maxTok,
                    frequencyPenalty: freq,
                    systemPrompt: systemPrompt,
                    extraHeaders: extraHeaders,
                    awsSigV4: awsSigV4
                )
            )
        }

        switch provider {
        case "ollama":
            let base = cfg?.string(forKey: "ollama_url") ?? user.ollamaUrl
            let url = try openAICompatURL(hostBase: base)
            let model = pickModel(cfg?.string(forKey: "llm_model"), user.ollamaModel)
            return openAIParams(providerId: provider, chatCompletionsURL: url, apiKey: nil, model: model)

        case "lmstudio":
            // Same host as model-list refresh: Preferences `lmstudio_url` (workspace copies were poisoning chat).
            let global = user.lmstudioUrl.trimmingCharacters(in: .whitespacesAndNewlines)
            let base = global.isEmpty
                ? OpenAICompatBaseURLResolution.effectiveLmStudioOpenAICompatDefault(user.lmstudioUrlDefault)
                : global
            let url = try openAICompatURL(hostBase: base)
            let model = pickModel(cfg?.string(forKey: "llm_model"), user.lmstudioModel)
            let key = pickKey("lmstudio_api_key", secrets.lmstudioApiKey)
            return openAIParams(providerId: provider, chatCompletionsURL: url, apiKey: key, model: model)

        case "omlx":
            let base = OpenAICompatBaseURLResolution.resolve(
                workspace: cfg?.string(forKey: "omlx_url"),
                global: user.omlxUrl
            )
            let url = try openAICompatURL(hostBase: base)
            let model = pickModel(cfg?.string(forKey: "llm_model"), user.omlxModel)
            let trimmedModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedModel.isEmpty else {
                throw ChatResolutionError.invalidURL(
                    "omlx: set llm_model (workspace) or omlx_model in ~/.grizzyclaw/config.yaml to a model id served by oMLX."
                )
            }
            let key = pickKey("omlx_api_key", secrets.omlxApiKey)
            return openAIParams(providerId: provider, chatCompletionsURL: url, apiKey: key, model: trimmedModel)

        case "vmlx":
            let base = OpenAICompatBaseURLResolution.resolve(
                workspace: cfg?.string(forKey: "vmlx_url"),
                global: user.vmlxUrl
            )
            let url = try openAICompatURL(hostBase: base)
            let model = pickModel(cfg?.string(forKey: "llm_model"), user.vmlxModel)
            let trimmedModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedModel.isEmpty else {
                throw ChatResolutionError.invalidURL(
                    "vmlx: set llm_model (workspace) or vmlx_model in ~/.grizzyclaw/config.yaml to a model id served by vMLX (often \"local\")."
                )
            }
            let key = pickKey("vmlx_api_key", secrets.vmlxApiKey)
            return openAIParams(providerId: provider, chatCompletionsURL: url, apiKey: key, model: trimmedModel)

        case "lmstudio_v1":
            let rawBase = OpenAICompatBaseURLResolution.resolveLmStudioV1Base(
                workspace: nil,
                global: user.lmstudioV1Url,
                globalOpenAICompat: user.lmstudioUrl
            )
            let base = Self.normalizeLmStudioV1Base(rawBase)
            guard let chatURL = URL(string: base + "/api/v1/chat") else {
                throw ChatResolutionError.invalidURL(rawBase)
            }
            guard let modelsURL = URL(string: base + "/api/v1/models") else {
                throw ChatResolutionError.invalidURL(rawBase)
            }
            let model = pickModel(cfg?.string(forKey: "llm_model"), user.lmstudioModel)
            let key = pickKey("lmstudio_v1_api_key", secrets.lmstudioV1ApiKey)
            return .lmStudioV1(
                LMStudioV1StreamParameters(
                    providerId: provider,
                    chatURL: LocalHTTPSession.preferIPv4Loopback(chatURL),
                    modelsURL: LocalHTTPSession.preferIPv4Loopback(modelsURL),
                    apiKey: key,
                    model: model,
                    temperature: temperature,
                    maxOutputTokens: maxTok,
                    repeatPenalty: lmStudioV1Repeat,
                    systemPrompt: systemPrompt
                )
            )

        case "mlx":
            guard HostArchitecture.isAppleSilicon else {
                throw ChatResolutionError.mlxRequiresAppleSilicon
            }
            let rawModel = pickModel(cfg?.string(forKey: "llm_model"), user.mlxModel)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !rawModel.isEmpty else {
                throw ChatResolutionError.mlxModelIdRequired
            }
            let revRaw = cfg?.string(forKey: "mlx_revision")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let revision = revRaw.isEmpty ? user.mlxRevision : revRaw
            let wsDir = cfg?.string(forKey: "mlx_models_directory")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let mergedDir = wsDir.isEmpty ? user.mlxModelsDirectory : wsDir
            let downloadBase: URL
            do {
                downloadBase = try GrizzyClawPaths.mlxDownloadRoot(
                    userConfiguredPath: mergedDir.isEmpty ? nil : mergedDir
                )
            } catch {
                throw ChatResolutionError.invalidURL("mlx_models: \(error.localizedDescription)")
            }
            return .mlx(
                MLXStreamParameters(
                    providerId: provider,
                    modelId: rawModel,
                    revision: revision,
                    temperature: temperature,
                    maxOutputTokens: maxTok,
                    systemPrompt: systemPrompt,
                    downloadBaseDirectory: downloadBase
                )
            )

        case "openai":
            let key = pickKey("openai_api_key", secrets.openaiApiKey)
            guard let key else { throw ChatResolutionError.missingAPIKey(provider: "openai") }
            let url = URL(string: "https://api.openai.com/v1/chat/completions")!
            let model = pickModel(cfg?.string(forKey: "llm_model"), user.openaiModel)
            return openAIParams(providerId: provider, chatCompletionsURL: url, apiKey: key, model: model)

        case "openrouter":
            let key = pickKey("openrouter_api_key", secrets.openrouterApiKey)
            guard let key else { throw ChatResolutionError.missingAPIKey(provider: "openrouter") }
            let url = URL(string: "https://openrouter.ai/api/v1/chat/completions")!
            let model = pickModel(cfg?.string(forKey: "llm_model"), routing.openrouterModel)
            return openAIParams(providerId: provider, chatCompletionsURL: url, apiKey: key, model: model)

        case "opencode_zen":
            let key = pickKey("opencode_zen_api_key", secrets.opencodeZenApiKey)
            guard let key else { throw ChatResolutionError.missingAPIKey(provider: "opencode_zen") }
            let url = URL(string: "https://opencode.ai/zen/v1/chat/completions")!
            let model = pickModel(cfg?.string(forKey: "llm_model"), routing.opencodeZenModel)
            return openAIParams(providerId: provider, chatCompletionsURL: url, apiKey: key, model: model)

        case "cursor":
            let key = pickKey("cursor_api_key", secrets.cursorApiKey)
            guard let key else { throw ChatResolutionError.missingAPIKey(provider: "cursor") }
            let raw = routing.cursorUrl
            guard !raw.isEmpty else {
                throw ChatResolutionError.invalidURL("cursor_url is empty in ~/.grizzyclaw/config.yaml")
            }
            let full = try openAICompatURL(hostBase: raw)
            let model = pickModel(cfg?.string(forKey: "llm_model"), routing.cursorModel)
            return openAIParams(providerId: provider, chatCompletionsURL: full, apiKey: key, model: model)

        case "custom":
            return try resolveCustomProvider(
                providerId: provider,
                cfg: cfg,
                user: user,
                secrets: secrets,
                pickKey: pickKey,
                pickModel: pickModel,
                openAIParams: { id, url, key, model in
                    openAIParams(providerId: id, chatCompletionsURL: url, apiKey: key, model: model)
                }
            )

        case "anthropic":
            let key = pickKey("anthropic_api_key", secrets.anthropicApiKey)
            guard let key else { throw ChatResolutionError.missingAPIKey(provider: "anthropic") }
            guard let messagesURL = URL(string: "https://api.anthropic.com/v1/messages") else {
                throw ChatResolutionError.invalidURL("https://api.anthropic.com/v1/messages")
            }
            let model = pickModel(cfg?.string(forKey: "llm_model"), user.anthropicModel)
            let maxA = max(1, maxTok)
            let caching = cfg?.bool(forKey: "anthropic_prompt_caching") ?? user.anthropicPromptCaching
            return .anthropic(
                AnthropicStreamParameters(
                    providerId: provider,
                    messagesURL: messagesURL,
                    apiKey: key,
                    model: model,
                    temperature: temperature,
                    maxTokens: maxA,
                    systemPrompt: systemPrompt,
                    promptCaching: caching
                )
            )

        case "gemini", "google":
            let key = pickKey("gemini_api_key", secrets.geminiApiKey)
            guard let key else { throw ChatResolutionError.missingAPIKey(provider: "gemini") }
            let base = cfg?.string(forKey: "gemini_url")?.trimmingCharacters(in: .whitespacesAndNewlines)
            let host = (base?.isEmpty == false ? base! : "https://generativelanguage.googleapis.com/v1beta/openai")
            let url = try openAICompatURL(hostBase: host)
            let model = pickModel(cfg?.string(forKey: "llm_model"), "gemini-2.0-flash")
            return openAIParams(providerId: "gemini", chatCompletionsURL: url, apiKey: key, model: model)

        case "azure", "azure_openai":
            let key = pickKey("azure_openai_api_key", secrets.azureOpenaiApiKey)
            guard let key else { throw ChatResolutionError.missingAPIKey(provider: "azure") }
            let base = cfg?.string(forKey: "azure_openai_url")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !base.isEmpty else {
                throw ChatResolutionError.invalidURL("azure_openai_url")
            }
            let url = try openAICompatURL(hostBase: base)
            let model = pickModel(cfg?.string(forKey: "llm_model"), "gpt-4o")
            return openAIParams(providerId: "azure", chatCompletionsURL: url, apiKey: key, model: model)

        case "bedrock", "amazon_bedrock":
            let model = pickModel(
                cfg?.string(forKey: "llm_model") ?? cfg?.string(forKey: "bedrock_model"),
                "anthropic.claude-sonnet-4-20250514-v1:0"
            )
            let proxy = (cfg?.string(forKey: "bedrock_url") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let protocolRaw = (
                cfg?.string(forKey: "bedrock_protocol") ?? ""
            ).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !proxy.isEmpty || protocolRaw == "openai" {
                let key = pickKey("bedrock_api_key", secrets.bedrockApiKey)
                let url: URL
                if !proxy.isEmpty {
                    url = try openAICompatURL(hostBase: proxy)
                } else {
                    let regionRaw = (
                        cfg?.string(forKey: "bedrock_region") ?? user.bedrockRegion
                    ).trimmingCharacters(in: .whitespacesAndNewlines)
                    let region = regionRaw.isEmpty ? "us-east-1" : regionRaw
                    guard let regional = URL(string: "https://bedrock-runtime.\(region).amazonaws.com/openai/v1/chat/completions") else {
                        throw ChatResolutionError.invalidURL("bedrock_region")
                    }
                    url = regional
                }
                return openAIParams(providerId: "bedrock", chatCompletionsURL: url, apiKey: key, model: model)
            }
            let regionRaw = (
                cfg?.string(forKey: "bedrock_region")
                    ?? user.bedrockRegion
            ).trimmingCharacters(in: .whitespacesAndNewlines)
            let region = regionRaw.isEmpty ? "us-east-1" : regionRaw
            let bearer = pickKey("bedrock_api_key", secrets.bedrockApiKey)
            let access = pickKey("aws_access_key_id", secrets.awsAccessKeyId)
            let secret = pickKey("aws_secret_access_key", secrets.awsSecretAccessKey)
            var sig: AWSSigV4Credentials?
            if let access, let secret, !access.isEmpty, !secret.isEmpty {
                sig = AWSSigV4Credentials(
                    accessKeyId: access,
                    secretAccessKey: secret,
                    sessionToken: pickKey("aws_session_token", secrets.awsSessionToken),
                    region: region,
                    service: "bedrock"
                )
            }
            if (bearer == nil || bearer?.isEmpty == true) && sig == nil {
                throw ChatResolutionError.missingAPIKey(provider: "bedrock")
            }
            return .bedrockConverse(
                BedrockConverseParameters(
                    region: region,
                    modelId: model,
                    apiKey: bearer,
                    awsSigV4: sig,
                    temperature: temperature,
                    maxTokens: maxTok,
                    systemPrompt: systemPrompt
                )
            )

        case "xai", "grok":
            let key = pickKey("xai_api_key", secrets.xaiApiKey)
            guard let key else { throw ChatResolutionError.missingAPIKey(provider: "xai") }
            let base = cfg?.string(forKey: "xai_url")?.trimmingCharacters(in: .whitespacesAndNewlines)
            let host = (base?.isEmpty == false ? base! : "https://api.x.ai/v1")
            let url = try openAICompatURL(hostBase: host)
            let model = pickModel(cfg?.string(forKey: "llm_model"), "grok-3")
            return openAIParams(providerId: "xai", chatCompletionsURL: url, apiKey: key, model: model)

        case "deepseek":
            let key = pickKey("deepseek_api_key", secrets.deepseekApiKey)
            guard let key else { throw ChatResolutionError.missingAPIKey(provider: "deepseek") }
            let base = cfg?.string(forKey: "deepseek_url")?.trimmingCharacters(in: .whitespacesAndNewlines)
            let host = (base?.isEmpty == false ? base! : "https://api.deepseek.com/v1")
            let url = try openAICompatURL(hostBase: host)
            let model = pickModel(cfg?.string(forKey: "llm_model"), "deepseek-chat")
            return openAIParams(providerId: "deepseek", chatCompletionsURL: url, apiKey: key, model: model)

        default:
            // Custom provider may be named something other than "custom" (Preferences → Name).
            if Self.isCustomProviderId(provider, user: user) {
                return try resolveCustomProvider(
                    providerId: provider,
                    cfg: cfg,
                    user: user,
                    secrets: secrets,
                    pickKey: pickKey,
                    pickModel: pickModel,
                    openAIParams: { id, url, key, model in
                        openAIParams(providerId: id, chatCompletionsURL: url, apiKey: key, model: model)
                    }
                )
            }
            throw ChatResolutionError.unsupportedProvider(provider)
        }
    }

    public static func isCustomProviderId(_ provider: String, user: UserConfigSnapshot) -> Bool {
        let p = provider.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if p == "custom" { return true }
        return p == user.effectiveCustomProviderId.lowercased()
    }

    private static func resolveCustomProvider(
        providerId: String,
        cfg: JSONValue?,
        user: UserConfigSnapshot,
        secrets: UserConfigSecrets,
        pickKey: (String, String?) -> String?,
        pickModel: (String?, String) -> String,
        openAIParams: (String, URL, String?, String) -> ResolvedLLMStreamRequest
    ) throws -> ResolvedLLMStreamRequest {
        let wsURL = cfg?.string(forKey: "custom_provider_url")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let globalURL = user.customProviderUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        let raw = !wsURL.isEmpty ? wsURL : globalURL
        guard !raw.isEmpty else {
            throw ChatResolutionError.invalidURL("custom_provider_url")
        }
        let full = try openAICompatURL(hostBase: raw)
        let key = pickKey("custom_provider_api_key", secrets.customProviderApiKey)
        let fallbackModel = {
            let m = user.customProviderModel.trimmingCharacters(in: .whitespacesAndNewlines)
            return m.isEmpty ? user.defaultModel : m
        }()
        let model = pickModel(cfg?.string(forKey: "llm_model"), fallbackModel)
        return openAIParams(providerId, full, key, model)
    }

    /// Aligns with `_normalize_v1_base_url` in `grizzyclaw/llm/lmstudio_v1.py`.
    public static func normalizeLmStudioV1Base(_ raw: String) -> String {
        var url = ModelListFetch.repairHTTPSchemeIfNeeded(raw)
        if url.isEmpty {
            return "http://localhost:1234"
        }
        if !url.hasPrefix("http://"), !url.hasPrefix("https://") {
            url = "http://\(url)"
        }
        url = url.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if url.contains("/v1"), !url.hasSuffix("/v1") {
            if let r = url.range(of: "/v1") {
                url = String(url[..<r.lowerBound]).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            }
        } else if url.hasSuffix("/v1") {
            url = String(url.dropLast(3)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        }
        if url.hasSuffix("/api") {
            url = String(url.dropLast(4)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        }
        return url.isEmpty ? "http://localhost:1234" : url
    }

    /// `hostBase` is e.g. `http://localhost:11434`, `http://192.168.1.10:8000/v1`, or `192.168.1.10:8000/v1`.
    static func openAICompatURL(hostBase: String) throws -> URL {
        guard let base = ModelListFetch.normalizeLmStudioOpenAICompatBaseForModelsList(hostBase) else {
            throw ChatResolutionError.invalidURL(hostBase)
        }
        guard let url = URL(string: base + "/chat/completions") else {
            throw ChatResolutionError.invalidURL(hostBase)
        }
        return LocalHTTPSession.preferIPv4Loopback(url)
    }
}

/// Heuristic vision-model detection for multimodal gating in chat.
public enum VisionModelSupport {
    public static func supportsVision(providerId: String, modelId: String) -> Bool {
        let p = providerId.lowercased()
        let m = modelId.lowercased()

        if p == "lmstudio" || p == "lmstudio_v1" {
            return true
        }
        if p == "anthropic" || m.contains("claude-3") || m.contains("claude-opus-4")
            || m.contains("claude-sonnet-4") || m.contains("claude-haiku-4")
        {
            return true
        }

        let visionTokens = [
            "gpt-4o", "gpt-4-turbo", "gpt-4.1", "gpt-4.5", "gpt-5", "vision",
            "llava", "qwen-vl", "qwen2-vl", "qwen3-vl", "pixtral", "gemini",
            "ministral", "vl-", "-vl", "moondream", "idefics", "phi-3.5-vision",
        ]
        if visionTokens.contains(where: { m.contains($0) }) { return true }
        if p == "mlx" {
            return visionTokens.contains(where: { m.contains($0) })
        }
        return false
    }

    public static func unsupportedVisionMessage(providerId: String, modelId: String) -> String {
        "Images were not sent: model \"\(modelId)\" (\(providerId)) does not appear to support vision. "
            + "Pick a vision-capable model (e.g. gpt-4o, Claude 3+, or an MLX *-VL* model)."
    }
}
