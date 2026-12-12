import XCTest
@testable import GrizzyClawAgent

final class SessionTrimTests: XCTestCase {
    func testTrimPreservesLatestUserWhenToolTraceExceedsCap() {
        var session: [ChatMessage] = [
            ChatMessage(role: .user, content: "Run the morning brief"),
        ]
        for i in 0..<24 {
            session.append(ChatMessage(role: .assistant, content: "step \(i)"))
            session.append(
                ChatMessage(role: .tool, content: "[Tool result mac-shell.execute_command]\noutput \(i)")
            )
        }

        let trimmed = SessionTrim.trim(session, maxMessages: 20)
        XCTAssertLessThanOrEqual(trimmed.count, 20)
        XCTAssertTrue(
            trimmed.contains(where: { $0.role == .user && $0.content == "Run the morning brief" }),
            "Qwen/Ornith chat templates raise TemplateException if the window has no user turn"
        )
    }

    func testTrimKeepsRecentUserWhenMultipleUserTurnsExist() {
        var session: [ChatMessage] = [
            ChatMessage(role: .user, content: "old prompt"),
            ChatMessage(role: .assistant, content: "old reply"),
        ]
        for i in 0..<10 {
            session.append(ChatMessage(role: .tool, content: "[Tool result x]\n\(i)"))
        }
        session.append(ChatMessage(role: .user, content: "new prompt"))
        session.append(ChatMessage(role: .assistant, content: "ack"))

        let trimmed = SessionTrim.trim(session, maxMessages: 8)
        XCTAssertTrue(trimmed.contains(where: { $0.role == .user && $0.content == "new prompt" }))
    }

    func testTrimNoOpWhenUnderCap() {
        let session = [
            ChatMessage(role: .user, content: "hi"),
            ChatMessage(role: .assistant, content: "hello"),
        ]
        XCTAssertEqual(SessionTrim.trim(session, maxMessages: 20), session)
    }
}
