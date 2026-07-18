import XCTest
@testable import GrizzyClawAgent

final class A2UIRendererTests: XCTestCase {
    func testHTMLContainsJSON() {
        let json = "[{\"title\":\"Hello\",\"body\":\"World\"}]"
        let html = A2UIRenderer.html(for: json)
        XCTAssertTrue(html.contains("Hello"))
        XCTAssertTrue(html.contains("World"))
    }

    func testFallbackOnInvalidJSON() {
        let html = A2UIRenderer.html(for: "not-json")
        XCTAssertTrue(html.contains("fallback") || html.contains("pre"))
    }

    func testFallbackHTML() {
        let html = A2UIRenderer.fallbackHTML(for: "<b>raw</b>")
        XCTAssertFalse(html.contains("<b>"))
        XCTAssertTrue(html.contains("&lt;b&gt;"))
    }
}
