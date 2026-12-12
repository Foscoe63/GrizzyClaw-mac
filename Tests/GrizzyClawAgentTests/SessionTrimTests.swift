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

final class SessionTrimChunkedTests: XCTestCase {
    private func chat(_ turns: Int) -> [ChatMessage] {
        (0..<turns).flatMap { i in
            [ChatMessage(role: .user, content: "u\(i)"), ChatMessage(role: .assistant, content: "a\(i)")]
        }
    }

    func testShortSessionIsUntouched() {
        let s = chat(3)
        XCTAssertEqual(SessionTrim.trimChunked(s, maxMessages: 20).count, 6)
    }

    func testWindowStartIsStableBetweenChunks() {
        var starts: [String] = []
        var session = chat(12)
        for i in 12..<20 {
            session.append(ChatMessage(role: .user, content: "u\(i)"))
            let kept = SessionTrim.trimChunked(session, maxMessages: 20, chunk: 8)
            XCTAssertLessThanOrEqual(kept.count, 20)
            XCTAssertEqual(kept.first?.role, .user)
            XCTAssertEqual(kept.last?.content, "u\(i)")
            starts.append(kept.first?.content ?? "")
            session.append(ChatMessage(role: .assistant, content: "a\(i)"))
        }
        // 8 consecutive turns must move the start at most twice (once per block of 8 messages ≈ 4 turns).
        XCTAssertLessThanOrEqual(Set(starts).count, 3)
    }

    func testAlwaysKeepsLatestUser() {
        let s = chat(30)
        let kept = SessionTrim.trimChunked(s, maxMessages: 10)
        XCTAssertEqual(kept.last?.content, "a29")
        XCTAssertTrue(kept.contains { $0.content == "u29" })
    }
}
