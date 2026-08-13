import XCTest
@testable import GrizzyClawAgent
import GrizzyClawCore

final class BedrockConverseTests: XCTestCase {
    func testConverseURLEncodesModel() {
        let url = BedrockConverseRequestBuilder.converseStreamURL(
            region: "us-west-2",
            modelId: "anthropic.claude-sonnet-4-20250514-v1:0"
        )
        XCTAssertEqual(
            url?.absoluteString,
            "https://bedrock-runtime.us-west-2.amazonaws.com/model/anthropic.claude-sonnet-4-20250514-v1%3A0/converse-stream"
        )
    }

    func testBodyIncludesSystemAndTools() throws {
        let params = BedrockConverseParameters(
            region: "us-east-1",
            modelId: "anthropic.claude-sonnet-4-20250514-v1:0",
            apiKey: nil,
            awsSigV4: AWSSigV4Credentials(accessKeyId: "A", secretAccessKey: "S", region: "us-east-1"),
            temperature: 0.2,
            maxTokens: 128,
            systemPrompt: "Be brief."
        )
        let tools: [[String: Any]] = [
            [
                "type": "function",
                "function": [
                    "name": "search",
                    "description": "Search",
                    "parameters": ["type": "object", "properties": [:] as [String: Any]],
                ],
            ],
        ]
        let data = BedrockConverseRequestBuilder.body(
            parameters: params,
            conversation: [ChatMessage(role: .user, content: "hi")],
            tools: tools
        )
        let obj = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertNotNil(obj["system"])
        XCTAssertNotNil(obj["toolConfig"])
        let messages = try XCTUnwrap(obj["messages"] as? [[String: Any]])
        XCTAssertEqual(messages.first?["role"] as? String, "user")
    }

    func testResolverUsesConverseForIAM() throws {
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
        guard case .bedrockConverse(let p) = resolved else {
            return XCTFail("expected converse, got \(resolved)")
        }
        XCTAssertEqual(p.region, "us-east-1")
        XCTAssertEqual(p.awsSigV4?.accessKeyId, "AKIATEST")
        XCTAssertTrue(p.converseStreamURL.absoluteString.contains("/converse-stream"))
    }

    func testResolverKeepsOpenAIProxy() throws {
        var secrets = UserConfigSecrets.empty
        secrets.bedrockApiKey = "bedrock-key"
        let ws = WorkspaceRecord.makeNew(
            id: "ws1",
            name: "Test",
            description: nil,
            icon: "",
            color: "",
            order: 0,
            config: .object([
                "llm_provider": .string("bedrock"),
                "llm_model": .string("anthropic.claude-sonnet-4-20250514-v1:0"),
                "bedrock_url": .string("https://proxy.example/v1"),
            ])
        )
        let resolved = try ChatParameterResolver.resolve(
            user: .empty,
            routing: .default,
            secrets: secrets,
            workspace: ws
        )
        guard case .openAICompatible(let p) = resolved else {
            return XCTFail("expected openai compat proxy")
        }
        XCTAssertTrue(p.chatCompletionsURL.absoluteString.contains("proxy.example"))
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
