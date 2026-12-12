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

    func testParsesButtonAndForm() {
        let btn = A2UIDocument.parse(#"{"type":"button","label":"Retry","prompt":"Try again"}"#)
        XCTAssertEqual(btn.first?.kind, .button)
        XCTAssertEqual(btn.first?.actions.first?.prompt, "Try again")
        let form = A2UIDocument.parse(
            #"{"type":"form","fields":[{"name":"q","label":"Query"}],"actions":[{"label":"Go","prompt":"Search"}]}"#
        )
        XCTAssertEqual(form.first?.kind, .form)
        XCTAssertEqual(form.first?.fields.count, 1)
        XCTAssertEqual(form.first?.actions.first?.label, "Go")
        let canvas = A2UIDocument.parse(#"{"type":"canvas","title":"Board","children":[{"title":"Card"}]}"#)
        XCTAssertEqual(canvas.first?.kind, .canvas)
        XCTAssertEqual(canvas.first?.children.count, 1)
    }

    func testParsesSurfaceRowAndCheckbox() {
        let surface = A2UIDocument.parse(
            #"{"type":"surface","dataModel":{"name":"Ada"},"components":[{"type":"row","children":[{"type":"checkbox","name":"ok","label":"OK","value":"true"}]}]}"#
        )
        XCTAssertEqual(surface.first?.kind, .surface)
        XCTAssertEqual(surface.first?.dataModel["name"], "Ada")
        XCTAssertEqual(surface.first?.children.first?.kind, .row)
        XCTAssertEqual(surface.first?.children.first?.children.first?.kind, .checkbox)
        XCTAssertEqual(surface.first?.children.first?.children.first?.fields.first?.name, "ok")
    }

    func testHTMLRendersTable() {
        let html = A2UIRenderer.html(for: #"{"type":"table","columns":["A"],"rows":[["1"]]}"#)
        XCTAssertTrue(html.contains("a2ui-table"))
    }
}
