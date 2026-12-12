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

final class InlineMarkdownTests: XCTestCase {
    func testBoldIsRenderedWithoutAsterisks() {
        let a = MessageTextSegment.inlineMarkdown("Exit code: **0** (success)")
        XCTAssertEqual(String(a.characters), "Exit code: 0 (success)")
        let bold = a.runs.contains { $0.inlinePresentationIntent?.contains(.stronglyEmphasized) == true }
        XCTAssertTrue(bold)
    }

    func testCodeSpanAndNewlinesArePreserved() {
        let a = MessageTextSegment.inlineMarkdown("Dir: `/tmp`\nnext line")
        XCTAssertEqual(String(a.characters), "Dir: /tmp\nnext line")
    }

    func testPlainTextUnchanged() {
        XCTAssertEqual(String(MessageTextSegment.inlineMarkdown("hello world").characters), "hello world")
    }
}

final class ProseBlockTests: XCTestCase {
    func testHeadingsListsAndParagraphs() {
        let t = "## Title\nIntro line\n- one\n- two\n  - nested\n1. first\n2) second"
        XCTAssertEqual(MessageProseBlock.parse(t), [
            .heading(level: 2, text: "Title"),
            .paragraph("Intro line"),
            .listItem(indent: 0, marker: "•", text: "one"),
            .listItem(indent: 0, marker: "•", text: "two"),
            .listItem(indent: 1, marker: "•", text: "nested"),
            .listItem(indent: 0, marker: "1.", text: "first"),
            .listItem(indent: 0, marker: "2.", text: "second"),
        ])
    }

    func testNotAHeadingOrListWithoutSpace() {
        XCTAssertEqual(MessageProseBlock.parse("#hashtag\n-dash\n3.14 is pi"),
                       [.paragraph("#hashtag\n-dash\n3.14 is pi")])
    }

    func testBoldAtLineStartIsNotAList() {
        XCTAssertEqual(MessageProseBlock.parse("**Exit code:** 0"), [.paragraph("**Exit code:** 0")])
    }
}
