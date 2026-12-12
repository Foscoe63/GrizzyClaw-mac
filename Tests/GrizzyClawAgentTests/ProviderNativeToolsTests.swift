import XCTest
@testable import GrizzyClawAgent
import GrizzyClawCore

final class ProviderToolSchemaBuilderTests: XCTestCase {
    func testOpenAIToolUsesCompositeName() {
        let discovery = MCPToolsDiscoveryResult(
            servers: [
                "demo": [
                    MCPToolDescriptor(name: "ping", description: "Ping tool", inputSchema: .object(["type": .string("object")])),
                ],
            ],
            errorMessage: nil
        )
        let tools = ProviderToolSchemaBuilder.openAITools(from: discovery, toolEnabled: { _, _ in true })
        XCTAssertEqual(tools.count, 1)
        let fn = tools[0]["function"] as? [String: Any]
        XCTAssertEqual(fn?["name"] as? String, "demo__ping")
    }

    func testNativeToolNamingRoundTrip() {
        XCTAssertEqual(NativeToolNaming.composite(server: "mac-shell", tool: "execute_command"), "mac-shell__execute_command")
        let split = NativeToolNaming.split("mac-shell__execute_command")
        XCTAssertEqual(split.server, "mac-shell")
        XCTAssertEqual(split.tool, "execute_command")
    }

    func testMLXAndLocalProvidersNativeToolSupport() {
        let params = MLXStreamParameters(
            providerId: "mlx",
            modelId: "mlx-community/Llama-3.2-3B-Instruct-4bit",
            revision: "main",
            temperature: 0.7,
            maxOutputTokens: 256,
            systemPrompt: "test",
            downloadBaseDirectory: URL(fileURLWithPath: "/tmp")
        )
        XCTAssertTrue(
            ProviderNativeTools.supports(
                .openAICompatible(
                    ResolvedChatParameters(
                        providerId: "ollama",
                        chatCompletionsURL: URL(string: "http://127.0.0.1:11434/v1/chat/completions")!,
                        apiKey: nil,
                        model: "llama3.2",
                        temperature: 0.7,
                        maxTokens: 128,
                        frequencyPenalty: nil,
                        systemPrompt: "test"
                    )
                )
            )
        )
        XCTAssertTrue(ProviderNativeTools.supports(.mlx(params)))
        XCTAssertFalse(ProviderNativeTools.supports(.lmStudioV1(
            LMStudioV1StreamParameters(
                providerId: "lmstudio_v1",
                chatURL: URL(string: "http://localhost:1234/api/v1/chat")!,
                modelsURL: URL(string: "http://localhost:1234/api/v1/models")!,
                apiKey: nil,
                model: "local",
                temperature: 0.7,
                maxOutputTokens: 256,
                repeatPenalty: nil,
                systemPrompt: "test"
            )
        )))
    }
}

final class ToolApprovalPolicyTests: XCTestCase {
    func testSafeShellSkipsApprovalWhenConfigured() {
        let needs = ToolApprovalPolicy.requiresApproval(
            server: "mac-shell",
            tool: "execute_command",
            arguments: ["command": "ls", "args": ["-la"]],
            skipSafeCommands: true,
            alwaysAllowedPairs: []
        )
        XCTAssertFalse(needs)
    }

    func testUnsafeShellRequiresApproval() {
        let needs = ToolApprovalPolicy.requiresApproval(
            server: "mac-shell",
            tool: "execute_command",
            arguments: ["command": "rm", "args": ["-rf", "/"]],
            skipSafeCommands: true,
            alwaysAllowedPairs: []
        )
        XCTAssertTrue(needs)
    }

    func testConfigApplyRequiresApproval() {
        let needs = ToolApprovalPolicy.requiresApproval(
            server: "grizzyclaw",
            tool: "config",
            arguments: ["action": "apply", "yaml": "theme: Dark"],
            skipSafeCommands: true,
            alwaysAllowedPairs: []
        )
        XCTAssertTrue(needs)
    }

    func testConfigPlanDoesNotRequireApproval() {
        let needs = ToolApprovalPolicy.requiresApproval(
            server: "grizzyclaw",
            tool: "config",
            arguments: ["action": "plan", "yaml": "theme: Dark"],
            skipSafeCommands: true,
            alwaysAllowedPairs: []
        )
        XCTAssertFalse(needs)
    }
}

final class VisionModelSupportTests: XCTestCase {
    func testDetectsGpt4o() {
        XCTAssertTrue(VisionModelSupport.supportsVision(providerId: "openai", modelId: "gpt-4o"))
    }

    func testDetectsClaude() {
        XCTAssertTrue(VisionModelSupport.supportsVision(providerId: "anthropic", modelId: "claude-sonnet-4-5-20250929"))
    }

    func testRejectsPlainLlama() {
        XCTAssertFalse(VisionModelSupport.supportsVision(providerId: "ollama", modelId: "llama3.2"))
    }

    func testLMStudioV1IsVisionCapable() {
        XCTAssertTrue(VisionModelSupport.supportsVision(providerId: "lmstudio_v1", modelId: "local-model"))
        XCTAssertTrue(VisionModelSupport.supportsVision(providerId: "lmstudio", modelId: "qwen2-vl"))
    }
}
