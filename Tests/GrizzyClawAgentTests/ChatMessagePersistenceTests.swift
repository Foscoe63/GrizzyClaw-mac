import XCTest
@testable import GrizzyClawAgent

final class ChatMessagePersistenceTests: XCTestCase {
    func testRoundTripsImageAttachments() {
        let msg = ChatMessage(
            role: .user,
            content: "look",
            imageAttachments: [ChatImageAttachment(filePath: "/tmp/x.png")]
        )
        let turn = msg.toPersistedTurn()
        XCTAssertEqual(turn.imagePaths, ["/tmp/x.png"])

        let restored = ChatMessage(persistedTurn: turn)
        XCTAssertEqual(restored.imageAttachments.map(\.filePath), ["/tmp/x.png"])
    }

    func testRoundTripsReasoningAndArtifacts() {
        let msg = ChatMessage(
            role: .assistant,
            content: "here",
            reasoningContent: "I thought about it",
            artifacts: [
                ChatArtifact(kind: .code, title: "Swift 1", language: "swift", content: "print(1)"),
            ]
        )
        let turn = msg.toPersistedTurn()
        XCTAssertEqual(turn.reasoning, "I thought about it")
        XCTAssertEqual(turn.artifacts?.count, 1)
        XCTAssertEqual(turn.artifacts?.first?.kind, "code")

        let restored = ChatMessage(persistedTurn: turn)
        XCTAssertEqual(restored.reasoningContent, "I thought about it")
        XCTAssertEqual(restored.artifacts.count, 1)
        XCTAssertEqual(restored.artifacts.first?.content, "print(1)")
    }
}
