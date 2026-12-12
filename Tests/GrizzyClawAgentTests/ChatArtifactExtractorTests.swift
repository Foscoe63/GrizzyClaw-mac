import XCTest
@testable import GrizzyClawAgent

final class ChatArtifactExtractorTests: XCTestCase {
    func testExtractsFencedCodeHtmlAndA2UI() {
        let text = """
        Here is code:
        ```swift
        print("hi")
        ```

        ```html
        <h1>Hello</h1>
        ```

        ```a2ui
        {"title":"Card","body":"Hi"}
        ```
        """
        let arts = ChatArtifactExtractor.extract(from: text)
        XCTAssertEqual(arts.count, 3)
        XCTAssertEqual(arts[0].kind, .code)
        XCTAssertEqual(arts[0].language, "swift")
        XCTAssertTrue(arts[0].content.contains("print"))
        XCTAssertEqual(arts[1].kind, .html)
        XCTAssertEqual(arts[2].kind, .a2ui)
        XCTAssertTrue(arts[0].suggestedFileName.hasSuffix(".swift"))
        XCTAssertTrue(arts[1].suggestedFileName.hasSuffix(".html"))
    }

    func testParsesShareArtifactToolEnvelope() throws {
        let envelope = """
        {"ok":true,"tool":"grizzyclaw.share_artifact","result":{"path":"/tmp/out.md","filename":"out.md","description":"Notes","content":"# Hello"}}
        """
        let art = try XCTUnwrap(ChatArtifactExtractor.fromShareArtifactToolResult(envelope))
        XCTAssertEqual(art.kind, .file)
        XCTAssertEqual(art.title, "Notes")
        XCTAssertEqual(art.filePath, "/tmp/out.md")
        XCTAssertEqual(art.content, "# Hello")
    }

    func testParsesShareArtifactFromToolTranscriptPrefix() {
        let transcript = """
        [Tool result grizzyclaw.share_artifact]
        {"ok":true,"tool":"grizzyclaw.share_artifact","result":{"path":"/tmp/x.txt","filename":"x.txt","content":"abc"}}
        """
        let arts = ChatArtifactExtractor.fromToolTranscript(transcript)
        XCTAssertEqual(arts.count, 1)
        XCTAssertEqual(arts[0].filePath, "/tmp/x.txt")
    }
}
