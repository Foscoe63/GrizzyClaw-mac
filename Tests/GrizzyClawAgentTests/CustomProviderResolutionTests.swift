import XCTest
import GrizzyClawCore
@testable import GrizzyClawAgent

final class CustomProviderResolutionTests: XCTestCase {
    func testResolvesCustomFromGlobalConfigWhenWorkspaceHasNoUrl() throws {
        let user = UserConfigSnapshot(
            parsing: [
                "custom_provider_name": "my-gateway",
                "custom_provider_url": "http://127.0.0.1:9000/v1",
                "custom_provider_model": "gpt-local",
                "default_llm_provider": "my-gateway",
            ],
            configPath: URL(fileURLWithPath: "/tmp/grizzy-test-config.yaml")
        )
        let workspaceJSON = """
        {"id":"ws_test","name":"Test","config":{"llm_provider":"my-gateway"}}
        """.data(using: .utf8)!
        let workspace = try JSONDecoder().decode(WorkspaceRecord.self, from: workspaceJSON)
        let resolved = try ChatParameterResolver.resolve(
            user: user,
            routing: .default,
            secrets: .empty,
            workspace: workspace
        )
        guard case .openAICompatible(let params) = resolved else {
            return XCTFail("expected openAICompatible")
        }
        XCTAssertEqual(params.providerId, "my-gateway")
        XCTAssertEqual(params.model, "gpt-local")
        XCTAssertTrue(params.chatCompletionsURL.absoluteString.contains("9000"))
        XCTAssertTrue(params.chatCompletionsURL.absoluteString.contains("chat/completions"))
    }

    func testIsCustomProviderIdMatchesNameCaseInsensitive() {
        let user = UserConfigSnapshot(
            parsing: [
                "custom_provider_name": "MyGateway",
                "custom_provider_url": "http://127.0.0.1:9000/v1",
            ],
            configPath: URL(fileURLWithPath: "/tmp/grizzy-test-config.yaml")
        )
        XCTAssertTrue(ChatParameterResolver.isCustomProviderId("mygateway", user: user))
        XCTAssertTrue(ChatParameterResolver.isCustomProviderId("custom", user: user))
        XCTAssertFalse(ChatParameterResolver.isCustomProviderId("openai", user: user))
    }
}
