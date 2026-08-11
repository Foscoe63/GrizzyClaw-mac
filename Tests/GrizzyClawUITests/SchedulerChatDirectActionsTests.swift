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

    @MainActor
    func testDetectsDeleteScheduledTaskIntent() {
        XCTAssertTrue(
            SchedulerChatDirectActions.shouldHandleDelete(
                userMessage: "please delete all scheduled tasks from the scheduler"
            )
        )
        XCTAssertTrue(
            SchedulerChatDirectActions.shouldHandleDelete(
                userMessage: "why haven't you deleted the scheduled tasks"
            )
        )
        XCTAssertFalse(SchedulerChatDirectActions.shouldHandleDelete(userMessage: "run scheduled task now"))
    }

    @MainActor
    func testInfersDeleteFromAssistantWhenUserAskedToDelete() {
        XCTAssertTrue(
            SchedulerChatDirectActions.shouldInferDeleteFromAssistant(
                "I'll delete each task using delete_scheduled_task.",
                userMessage: "they are still listed in the scheduler"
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
