import Foundation
import Yams

/// API keys and other secrets read from `config.yaml` for LLM calls only — do not log or expose in UI.
public struct UserConfigSecrets: Sendable {
    public var openaiApiKey: String?
    public var anthropicApiKey: String?
    public var openrouterApiKey: String?
    public var cursorApiKey: String?
    public var opencodeZenApiKey: String?
    public var lmstudioApiKey: String?
    public var lmstudioV1ApiKey: String?
    public var omlxApiKey: String?
    public var vmlxApiKey: String?
    public var customProviderApiKey: String?
    public var geminiApiKey: String?
    public var azureOpenaiApiKey: String?
    public var bedrockApiKey: String?
    public var xaiApiKey: String?
    public var deepseekApiKey: String?
    public var awsAccessKeyId: String?
    public var awsSecretAccessKey: String?
    public var awsSessionToken: String?
    public var skillMarketplaceToken: String?

    public static let empty = UserConfigSecrets(
        openaiApiKey: nil,
        anthropicApiKey: nil,
        openrouterApiKey: nil,
        cursorApiKey: nil,
        opencodeZenApiKey: nil,
        lmstudioApiKey: nil,
        lmstudioV1ApiKey: nil,
        omlxApiKey: nil,
        vmlxApiKey: nil,
        customProviderApiKey: nil,
        geminiApiKey: nil,
        azureOpenaiApiKey: nil,
        bedrockApiKey: nil,
        xaiApiKey: nil,
        deepseekApiKey: nil,
        awsAccessKeyId: nil,
        awsSecretAccessKey: nil,
        awsSessionToken: nil,
        skillMarketplaceToken: nil
    )

    public init(
        openaiApiKey: String?,
        anthropicApiKey: String?,
        openrouterApiKey: String?,
        cursorApiKey: String?,
        opencodeZenApiKey: String?,
        lmstudioApiKey: String?,
        lmstudioV1ApiKey: String?,
        omlxApiKey: String?,
        vmlxApiKey: String?,
        customProviderApiKey: String?,
        geminiApiKey: String? = nil,
        azureOpenaiApiKey: String? = nil,
        bedrockApiKey: String? = nil,
        xaiApiKey: String? = nil,
        deepseekApiKey: String? = nil,
        awsAccessKeyId: String? = nil,
        awsSecretAccessKey: String? = nil,
        awsSessionToken: String? = nil,
        skillMarketplaceToken: String? = nil
    ) {
        self.openaiApiKey = openaiApiKey
        self.anthropicApiKey = anthropicApiKey
        self.openrouterApiKey = openrouterApiKey
        self.cursorApiKey = cursorApiKey
        self.opencodeZenApiKey = opencodeZenApiKey
        self.lmstudioApiKey = lmstudioApiKey
        self.lmstudioV1ApiKey = lmstudioV1ApiKey
        self.omlxApiKey = omlxApiKey
        self.vmlxApiKey = vmlxApiKey
        self.customProviderApiKey = customProviderApiKey
        self.geminiApiKey = geminiApiKey
        self.azureOpenaiApiKey = azureOpenaiApiKey
        self.bedrockApiKey = bedrockApiKey
        self.xaiApiKey = xaiApiKey
        self.deepseekApiKey = deepseekApiKey
        self.awsAccessKeyId = awsAccessKeyId
        self.awsSecretAccessKey = awsSecretAccessKey
        self.awsSessionToken = awsSessionToken
        self.skillMarketplaceToken = skillMarketplaceToken
    }

    init(parsing dict: [String: Any]) {
        func s(_ k: String) -> String? {
            guard let v = dict[k], !(v is NSNull) else { return nil }
            if let str = v as? String {
                let t = str.trimmingCharacters(in: .whitespacesAndNewlines)
                return t.isEmpty ? nil : t
            }
            return nil
        }

        self.init(
            openaiApiKey: s("openai_api_key"),
            anthropicApiKey: s("anthropic_api_key"),
            openrouterApiKey: s("openrouter_api_key"),
            cursorApiKey: s("cursor_api_key"),
            opencodeZenApiKey: s("opencode_zen_api_key"),
            lmstudioApiKey: s("lmstudio_api_key"),
            lmstudioV1ApiKey: s("lmstudio_v1_api_key"),
            omlxApiKey: s("omlx_api_key"),
            vmlxApiKey: s("vmlx_api_key"),
            customProviderApiKey: s("custom_provider_api_key"),
            geminiApiKey: s("gemini_api_key"),
            azureOpenaiApiKey: s("azure_openai_api_key"),
            bedrockApiKey: s("bedrock_api_key"),
            xaiApiKey: s("xai_api_key"),
            deepseekApiKey: s("deepseek_api_key"),
            awsAccessKeyId: s("aws_access_key_id"),
            awsSecretAccessKey: s("aws_secret_access_key"),
            awsSessionToken: s("aws_session_token"),
            skillMarketplaceToken: s("skill_marketplace_token")
        )
    }

    /// Non-empty Keychain values override YAML (same account names as `config.yaml` keys).
    public func mergedWithKeychain() -> UserConfigSecrets {
        func pick(_ yaml: String?, _ account: GrizzyClawKeychain.Account) -> String? {
            if let k = GrizzyClawKeychain.string(for: account) { return k }
            return yaml
        }

        return UserConfigSecrets(
            openaiApiKey: pick(openaiApiKey, .openaiApiKey),
            anthropicApiKey: pick(anthropicApiKey, .anthropicApiKey),
            openrouterApiKey: pick(openrouterApiKey, .openrouterApiKey),
            cursorApiKey: pick(cursorApiKey, .cursorApiKey),
            opencodeZenApiKey: pick(opencodeZenApiKey, .opencodeZenApiKey),
            lmstudioApiKey: pick(lmstudioApiKey, .lmstudioApiKey),
            lmstudioV1ApiKey: pick(lmstudioV1ApiKey, .lmstudioV1ApiKey),
            omlxApiKey: pick(omlxApiKey, .omlxApiKey),
            vmlxApiKey: pick(vmlxApiKey, .vmlxApiKey),
            customProviderApiKey: pick(customProviderApiKey, .customProviderApiKey),
            geminiApiKey: pick(geminiApiKey, .geminiApiKey),
            azureOpenaiApiKey: pick(azureOpenaiApiKey, .azureOpenaiApiKey),
            bedrockApiKey: pick(bedrockApiKey, .bedrockApiKey),
            xaiApiKey: pick(xaiApiKey, .xaiApiKey),
            deepseekApiKey: pick(deepseekApiKey, .deepseekApiKey),
            awsAccessKeyId: pick(awsAccessKeyId, .awsAccessKeyId),
            awsSecretAccessKey: pick(awsSecretAccessKey, .awsSecretAccessKey),
            awsSessionToken: pick(awsSessionToken, .awsSessionToken),
            skillMarketplaceToken: pick(skillMarketplaceToken, .skillMarketplaceToken)
        )
    }
}

extension UserConfigLoader {
    /// Loads API keys from the same `config.yaml` used by the Python app (never print these values).
    public static func loadSecrets(at url: URL = GrizzyClawPaths.configYAML) throws -> UserConfigSecrets {
        guard FileManager.default.fileExists(atPath: url.path) else {
            return .empty
        }
        guard let yamlText = String(data: try Data(contentsOf: url), encoding: .utf8) else {
            throw UserConfigLoader.LoadError.notUTF8(url)
        }
        let parsed = try Yams.load(yaml: yamlText)
        let dict = (parsed as? [String: Any]) ?? [:]
        return UserConfigSecrets(parsing: dict)
    }

    /// YAML secrets plus Keychain overrides (preferred when a Keychain item exists).
    public static func loadSecretsWithKeychain(at url: URL = GrizzyClawPaths.configYAML) throws -> UserConfigSecrets {
        try loadSecrets(at: url).mergedWithKeychain()
    }
}
