import XCTest
@testable import GrizzyClawMLX
import GrizzyClawAgent

final class MLXStreamClientTests: XCTestCase {
    func testSanitizeBreaksJinjaDirectives() {
        XCTAssertEqual(
            MLXStreamClient.sanitizeForHFChatTemplate("use {{ user.name }}"),
            "use { { user.name }}"
        )
        XCTAssertEqual(
            MLXStreamClient.sanitizeForHFChatTemplate("{% if x %}hi{% endif %}"),
            "{ % if x %}hi{ % endif %}"
        )
    }

    func testSanitizeLeavesPlainTextUntouched() {
        let text = "Just a normal prompt with braces {like} this and no directives."
        XCTAssertEqual(MLXStreamClient.sanitizeForHFChatTemplate(text), text)
    }

    func testMergeToolMessagesIntoFollowingUser() {
        let messages = [
            ChatMessage(role: .user, content: "Please look it up"),
            ChatMessage(role: .tool, content: "Result: 42"),
            ChatMessage(role: .user, content: "Thanks"),
        ]
        let folded = MLXStreamClient.mergeToolMessagesIntoFollowingUser(messages)
        XCTAssertEqual(folded.count, 2)
        XCTAssertEqual(folded[0].role, .user)
        XCTAssertEqual(folded[0].content, "Please look it up")
        XCTAssertEqual(folded[1].role, .user)
        XCTAssertEqual(folded[1].content, "Result: 42\n\nThanks")
    }

    func testMergeConsecutiveToolMessages() {
        let messages = [
            ChatMessage(role: .tool, content: "one"),
            ChatMessage(role: .tool, content: "two"),
            ChatMessage(role: .user, content: "continue"),
        ]
        let folded = MLXStreamClient.mergeToolMessagesIntoFollowingUser(messages)
        XCTAssertEqual(folded.count, 1)
        XCTAssertEqual(folded[0].content, "one\n\ntwo\n\ncontinue")
    }

    func testMergeToolMessageAtEndBecomesUserFallback() {
        let messages = [
            ChatMessage(role: .user, content: "hi"),
            ChatMessage(role: .tool, content: "stray output"),
        ]
        let folded = MLXStreamClient.mergeToolMessagesIntoFollowingUser(messages)
        XCTAssertEqual(folded.count, 2)
        XCTAssertEqual(folded[1].role, .user)
        XCTAssertEqual(folded[1].content, "[Tool output]\nstray output")
    }

    func testMergeLeavesNonToolMessagesAlone() {
        let messages = [
            ChatMessage(role: .system, content: "sys"),
            ChatMessage(role: .user, content: "user"),
            ChatMessage(role: .assistant, content: "assistant"),
        ]
        XCTAssertEqual(MLXStreamClient.mergeToolMessagesIntoFollowingUser(messages), messages)
    }

    func testMergeEmptyConversation() {
        XCTAssertEqual(MLXStreamClient.mergeToolMessagesIntoFollowingUser([]), [])
    }

    func testMLXToolSpecsFromOpenAIShape() {
        let tools: [[String: Any]] = [
            [
                "type": "function",
                "function": [
                    "name": "grizzyclaw__get_status",
                    "description": "Status",
                    "parameters": ["type": "object", "properties": [:] as [String: Any]],
                ] as [String: Any],
            ],
        ]
        let specs = MLXStreamClient.mlxToolSpecs(from: tools)
        XCTAssertEqual(specs?.count, 1)
        XCTAssertEqual(specs?.first?["type"] as? String, "function")
    }
}
