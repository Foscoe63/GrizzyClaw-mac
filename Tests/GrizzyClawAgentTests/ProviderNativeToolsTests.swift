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
}
