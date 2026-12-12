import XCTest
@testable import GrizzyClawAgent

final class LLMStreamUnrecognizedKeysTests: XCTestCase {
    func testDetectsLMStudioUnrecognizedTools() {
        let body = """
        {"error":{"message":"Unrecognized key(s) in object: 'tools'","type":"invalid_request","code":"unrecognized_keys"}}
        """
        XCTAssertTrue(LLMStreamUnrecognizedKeys.rejectsTools(body))
    }

    func testIgnoresUnrelated400() {
        XCTAssertFalse(LLMStreamUnrecognizedKeys.rejectsTools(#"{"error":{"message":"model not found"}}"#))
        XCTAssertFalse(LLMStreamUnrecognizedKeys.rejectsTools(""))
    }

    func testCapabilityCacheRemembersURL() {
        let cap = OpenAICompatToolCapability()
        let url = URL(string: "http://127.0.0.1:1234/v1/chat/completions")!
        XCTAssertTrue(cap.allowsTools(on: url))
        cap.markToolsUnsupported(on: url)
        XCTAssertFalse(cap.allowsTools(on: url))
        cap.resetForTests()
        XCTAssertTrue(cap.allowsTools(on: url))
    }

    func testPayloadOmitsToolsWhenDisabled() {
        let params = ResolvedChatParameters(
            providerId: "lmstudio",
            chatCompletionsURL: URL(string: "http://127.0.0.1:1234/v1/chat/completions")!,
            apiKey: nil,
            model: "local",
            temperature: 0.2,
            maxTokens: 128,
            frequencyPenalty: nil,
            systemPrompt: "sys"
        )
        let messages: [[String: Any]] = [["role": "user", "content": "hi"]]
        let tools: [[String: Any]] = [
            ["type": "function", "function": ["name": "demo__ping", "parameters": ["type": "object"]]],
        ]
        let withTools = OpenAICompatibleStreamClient.chatCompletionsPayload(
            parameters: params,
            messages: messages,
            includeTools: true,
            providerTools: tools
        )
        XCTAssertNotNil(withTools["tools"])
        XCTAssertEqual(withTools["tool_choice"] as? String, "auto")

        let without = OpenAICompatibleStreamClient.chatCompletionsPayload(
            parameters: params,
            messages: messages,
            includeTools: false,
            providerTools: tools
        )
        XCTAssertNil(without["tools"])
        XCTAssertNil(without["tool_choice"])
    }

    func testErrorHintMentionsToolsNotModelId() {
        let err = LLMStreamHTTPError.httpStatus(
            400,
            #"{"error":{"message":"Unrecognized key(s) in object: 'tools'","type":"invalid_request","code":"unrecognized_keys"}}"#
        )
        let text = LLMErrorHints.formattedMessage(for: err)
        XCTAssertTrue(text.localizedCaseInsensitiveContains("tools"), text)
        XCTAssertFalse(text.contains("unknown model id"), text)
    }
}
