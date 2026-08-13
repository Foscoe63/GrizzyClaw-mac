import XCTest
@testable import GrizzyClawAgent
import GrizzyClawCore

final class CloudProviderResolutionTests: XCTestCase {
    func testGeminiRequiresKey() {
        XCTAssertThrowsError(
            try ChatParameterResolver.resolve(
                user: .empty,
                routing: .default,
                secrets: .empty,
                workspace: workspace(provider: "gemini", model: "gemini-2.0-flash")
            )
        ) { error in
            guard case ChatResolutionError.missingAPIKey(let p) = error else {
                return XCTFail("expected missingAPIKey, got \(error)")
            }
            XCTAssertEqual(p, "gemini")
        }
    }

    func testGeminiResolvesOpenAICompatURL() throws {
        let secrets = UserConfigSecrets.empty.with(geminiApiKey: "gk-test")
        let resolved = try ChatParameterResolver.resolve(
            user: .empty,
            routing: .default,
            secrets: secrets,
            workspace: workspace(provider: "gemini", model: "gemini-2.0-flash")
        )
        guard case .openAICompatible(let p) = resolved else {
            return XCTFail("expected openAICompatible")
        }
        XCTAssertEqual(p.providerId, "gemini")
        XCTAssertTrue(p.chatCompletionsURL.absoluteString.contains("generativelanguage.googleapis.com"))
        XCTAssertEqual(p.model, "gemini-2.0-flash")
    }

    func testDeepSeekAndXAIDefaults() throws {
        let secrets = UserConfigSecrets(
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
            xaiApiKey: "xai",
            deepseekApiKey: "ds"
        )
        let xai = try ChatParameterResolver.resolve(
            user: .empty,
            routing: .default,
            secrets: secrets,
            workspace: workspace(provider: "xai", model: "grok-3")
        )
        guard case .openAICompatible(let xp) = xai else { return XCTFail("xai") }
        XCTAssertTrue(xp.chatCompletionsURL.absoluteString.contains("api.x.ai"))

        let ds = try ChatParameterResolver.resolve(
            user: .empty,
            routing: .default,
            secrets: secrets,
            workspace: workspace(provider: "deepseek", model: "deepseek-chat")
        )
        guard case .openAICompatible(let dp) = ds else { return XCTFail("deepseek") }
        XCTAssertTrue(dp.chatCompletionsURL.absoluteString.contains("deepseek.com"))
    }

    func testBedrockRegionalBearerURL() throws {
        var secrets = UserConfigSecrets.empty
        secrets.bedrockApiKey = "bedrock-key"
        var user = UserConfigSnapshot.empty
        user.bedrockRegion = "us-west-2"
        let resolved = try ChatParameterResolver.resolve(
            user: user,
            routing: .default,
            secrets: secrets,
            workspace: workspace(provider: "bedrock", model: "anthropic.claude-sonnet-4-20250514-v1:0")
        )
        guard case .bedrockConverse(let p) = resolved else { return XCTFail("bedrock") }
        XCTAssertEqual(p.region, "us-west-2")
        XCTAssertEqual(p.apiKey, "bedrock-key")
        XCTAssertTrue(p.converseStreamURL.absoluteString.contains("bedrock-runtime.us-west-2.amazonaws.com"))
        XCTAssertTrue(p.converseStreamURL.absoluteString.contains("/converse-stream"))
    }

    func testBedrockSigV4WithoutBearer() throws {
        var secrets = UserConfigSecrets.empty
        secrets.awsAccessKeyId = "AKIATEST"
        secrets.awsSecretAccessKey = "secret"
        var user = UserConfigSnapshot.empty
        user.bedrockRegion = "us-east-1"
        let resolved = try ChatParameterResolver.resolve(
            user: user,
            routing: .default,
            secrets: secrets,
            workspace: workspace(provider: "bedrock", model: "anthropic.claude-sonnet-4-20250514-v1:0")
        )
        guard case .bedrockConverse(let p) = resolved else { return XCTFail("bedrock sigv4") }
        XCTAssertNil(p.apiKey)
        XCTAssertEqual(p.awsSigV4?.accessKeyId, "AKIATEST")
        XCTAssertEqual(p.awsSigV4?.region, "us-east-1")
        XCTAssertEqual(p.awsSigV4?.service, "bedrock")
    }

    func testAzureRequiresURL() {
        var secrets = UserConfigSecrets.empty
        secrets.azureOpenaiApiKey = "az"
        XCTAssertThrowsError(
            try ChatParameterResolver.resolve(
                user: .empty,
                routing: .default,
                secrets: secrets,
                workspace: workspace(provider: "azure", model: "gpt-4o")
            )
        )
    }

    func testAnthropicPromptCachingFlag() throws {
        var secrets = UserConfigSecrets.empty
        secrets.anthropicApiKey = "sk-ant"
        var user = UserConfigSnapshot.empty
        user.anthropicPromptCaching = true
        let resolved = try ChatParameterResolver.resolve(
            user: user,
            routing: .default,
            secrets: secrets,
            workspace: workspace(provider: "anthropic", model: "claude-sonnet-4-5-20250929")
        )
        guard case .anthropic(let p) = resolved else { return XCTFail("anthropic") }
        XCTAssertTrue(p.promptCaching)
    }

    private func workspace(provider: String, model: String) -> WorkspaceRecord {
        WorkspaceRecord.makeNew(
            id: "ws1",
            name: "Test",
            description: nil,
            icon: "",
            color: "",
            order: 0,
            config: .object([
                "llm_provider": .string(provider),
                "llm_model": .string(model),
            ])
        )
    }
}

private extension UserConfigSecrets {
    func with(geminiApiKey: String?) -> UserConfigSecrets {
        var copy = self
        copy.geminiApiKey = geminiApiKey
        return copy
    }
}
