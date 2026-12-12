import XCTest
@testable import GrizzyClawUI

final class MessageTextSegmentsTests: XCTestCase {
    func testProseOnly() {
        XCTAssertEqual(MessageTextSegment.parse("hello\nworld"), [.prose("hello\nworld")])
    }

    func testSplitsProseAndCode() {
        let t = "Done:\n```sh\necho hi\n```\nAll good."
        XCTAssertEqual(MessageTextSegment.parse(t), [
            .prose("Done:"), .code(language: "sh", body: "echo hi"), .prose("All good."),
        ])
    }

    func testUnclosedFenceWhileStreamingIsCode() {
        XCTAssertEqual(MessageTextSegment.parse("x\n```\nls"), [.prose("x"), .code(language: "", body: "ls")])
    }

    func testTextIsNeverDuplicated() {
        let t = "a\n```\nb\n```\nc"
        let joined = MessageTextSegment.parse(t).map { seg -> String in
            switch seg { case .prose(let s): return s; case .code(_, let b): return b }
        }.joined()
        XCTAssertEqual(joined.filter { $0 == "b" }.count, 1)
    }
}
