import XCTest
@testable import GrizzyClawAgent

final class A2UIDocumentTests: XCTestCase {
    func testParsesCardArray() {
        let nodes = A2UIDocument.parse(#"[{"title":"Hello","body":"World"}]"#)
        XCTAssertEqual(nodes.count, 1)
        XCTAssertEqual(nodes.first?.title, "Hello")
        XCTAssertEqual(nodes.first?.body, "World")
    }

    func testParsesTable() {
        let json = #"{"type":"table","title":"Scores","columns":["Name","Pts"],"rows":[["Ada",10],["Grace",12]]}"#
        let nodes = A2UIDocument.parse(json)
        XCTAssertEqual(nodes.first?.kind, .table)
        XCTAssertEqual(nodes.first?.columns, ["Name", "Pts"])
        XCTAssertEqual(nodes.first?.rows.count, 2)
    }

    func testParsesChartAndMetrics() {
        let chart = A2UIDocument.parse(#"{"type":"chart","title":"Load","values":[1,4,2]}"#)
        XCTAssertEqual(chart.first?.chartValues, [1, 4, 2])
        let metrics = A2UIDocument.parse(#"{"type":"metric","metrics":[{"label":"CPU","value":"12%"}]}"#)
        XCTAssertEqual(metrics.first?.metrics.first?.label, "CPU")
        XCTAssertEqual(metrics.first?.metrics.first?.value, "12%")
    }

    func testHTMLRendersTable() {
        let html = A2UIRenderer.html(for: #"{"type":"table","columns":["A"],"rows":[["1"]]}"#)
        XCTAssertTrue(html.contains("a2ui-table"))
    }
}
