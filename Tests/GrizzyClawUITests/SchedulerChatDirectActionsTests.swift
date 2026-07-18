import XCTest
import GrizzyClawAgent
@testable import GrizzyClawUI

final class SchedulerChatDirectActionsTests: XCTestCase {
    @MainActor
    func testDetectsRunScheduledTaskIntent() {
        XCTAssertTrue(
            SchedulerChatDirectActions.shouldHandleRun(
                userMessage: "run the scheduled task and watch for errors or problems"
            )
        )
        XCTAssertFalse(SchedulerChatDirectActions.shouldHandleRun(userMessage: "what is the weather"))
    }

    @MainActor
    func testInfersFromAssistantWhenUserAskedToRun() {
        XCTAssertTrue(
            SchedulerChatDirectActions.shouldInferFromAssistant(
                "<tool_call>\n<tool_call>",
                userMessage: "run scheduled task now"
            )
        )
    }

    func testStripsOrphanToolCallTags() {
        let raw = """
        Let me try.
        <tool_call>
        <tool_call>
        Default
        """
        let stripped = ToolCallCommandParsing.stripToolCallBlocks(raw)
        XCTAssertFalse(stripped.lowercased().contains("<tool_call>"))
        XCTAssertTrue(stripped.contains("Default"))
    }
}
