import XCTest
import GrizzyClawCore

final class ScheduledTaskPostActionTemplatesTests: XCTestCase {
    func testSubstitutesPlaceholdersInNestedArguments() {
        let context = ScheduledTaskTemplateContext(
            taskName: "Nightly Security Check",
            message: "Run security scan",
            result: "All clear"
        )
        let args: [String: JSONValue] = [
            "filepath": .string("Scheduled/{{task_name}}.md"),
            "content": .string("{{result}} — {{message}} on {{date}}"),
        ]
        let out = ScheduledTaskPostActionTemplates.substituteArguments(args, context: context)
        XCTAssertEqual(out["filepath"] as? String, "Scheduled/Nightly Security Check.md")
        let content = out["content"] as? String ?? ""
        XCTAssertTrue(content.hasPrefix("All clear — Run security scan on "))
    }
}
