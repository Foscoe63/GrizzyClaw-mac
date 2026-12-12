import XCTest
import GrizzyClawCore
@testable import GrizzyClawAgent

final class PromptAugmentorTests: XCTestCase {
    func testInternalSchedulerToolHasDescriptionInDiscovery() {
        let merged = MCPToolsDiscoveryResult(servers: [:], errorMessage: nil).mergingPythonInternalTools()
        let createTool = merged.servers["grizzyclaw"]?.first(where: { $0.name == "create_scheduled_task" })
        XCTAssertTrue(createTool?.description.contains("GrizzyClaw Scheduler") == true)
        XCTAssertNotNil(createTool?.inputSchema)
    }

    func testMcpSuffixIncludesAllEnabledToolsWithoutCap() {
        let tools = (1...60).map { i in
            MCPToolDescriptor(name: "tool_\(i)", description: "Description \(i)")
        }
        let discovery = MCPToolsDiscoveryResult(
            servers: ["demo": tools],
            errorMessage: nil
        )

        let suffix = MCPSystemPromptAugmentor.mcpSuffix(discovery: discovery) { _, _ in true }

        XCTAssertTrue(suffix.contains("demo.tool_1"))
        XCTAssertTrue(suffix.contains("demo.tool_48"))
        XCTAssertTrue(suffix.contains("demo.tool_60"))
    }

    func testSkillsSuffixIncludesBuiltinAndCustomSkills() {
        let suffix = SkillPromptAugmentor.skillsSuffix(enabledSkillIDs: [
            "scheduler",
            "github",
            "my_custom_skill",
        ])

        XCTAssertTrue(suffix.contains("Enabled ClawHub skills"))
        XCTAssertTrue(suffix.contains("scheduler"))
        XCTAssertTrue(suffix.contains("Scheduler"))
        XCTAssertTrue(suffix.contains("github"))
        XCTAssertTrue(suffix.contains("GitHub"))
        XCTAssertTrue(suffix.contains("my_custom_skill"))
        XCTAssertTrue(suffix.contains("Custom installed skill enabled for this workspace"))
    }

    func testSchedulerSkillSuffixPrefersBuiltInSchedulingTool() {
        let suffix = SkillPromptAugmentor.skillsSuffix(enabledSkillIDs: ["scheduler"])
        XCTAssertTrue(suffix.contains("prefer grizzyclaw.create_scheduled_task"))
        XCTAssertTrue(suffix.contains("instead of generating standalone code"))
    }

    func testSchedulerAndCalendarSkillsExplainDifference() {
        let suffix = SkillPromptAugmentor.skillsSuffix(enabledSkillIDs: ["scheduler", "calendar"])
        XCTAssertTrue(suffix.contains("scheduler"))
        XCTAssertTrue(suffix.contains("calendar"))
        XCTAssertTrue(suffix.contains("not calendar events"))
        XCTAssertTrue(suffix.contains("not background scheduler jobs"))
    }

    func testMcpSuffixWarnsAgainstInventedEventsToolNames() {
        let discovery = MCPToolsDiscoveryResult(
            servers: ["grizzyclaw": [MCPToolDescriptor(name: "create_scheduled_task", description: "Create task")]],
            errorMessage: nil
        )
        let suffix = MCPSystemPromptAugmentor.mcpSuffix(discovery: discovery) { _, _ in true }
        XCTAssertTrue(suffix.contains("Do not invent server names like `mcp.events`"))
        XCTAssertTrue(suffix.contains("tool names like `events`"))
        XCTAssertTrue(suffix.contains("Never create system crontab entries"))
    }

    func testMcpSuffixDocumentsMacuseLowContextNamesArgument() {
        let discovery = MCPToolsDiscoveryResult(
            servers: [
                "MacUse": [
                    MCPToolDescriptor(name: "get_tool_definitions", description: "Discover Macuse tools"),
                    MCPToolDescriptor(name: "call_tool_by_name", description: "Run a Macuse tool by name"),
                ],
            ],
            errorMessage: nil
        )
        let suffix = MCPSystemPromptAugmentor.mcpSuffix(discovery: discovery) { _, _ in true }
        XCTAssertTrue(suffix.contains(#""names": ["*"]"#) || suffix.contains("\"names\": [\"*\"]"), suffix)
        XCTAssertTrue(suffix.localizedCaseInsensitiveContains("call_tool_by_name"), suffix)
        XCTAssertTrue(suffix.localizedCaseInsensitiveContains("Low Context"), suffix)
    }

    func testCanvasSuffixGuidesA2UIAndAvoidsFakeImages() {
        let suffix = CanvasPromptAugmentor.suffix()

        XCTAssertTrue(suffix.contains("Visual Canvas"))
        XCTAssertTrue(suffix.contains("```a2ui"))
        XCTAssertTrue(suffix.contains("no prose before or after"))
        XCTAssertTrue(suffix.contains("Do not invent screenshot file paths"))
        XCTAssertTrue(suffix.contains("prefer a single ```a2ui block"))
    }
}
