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
}
