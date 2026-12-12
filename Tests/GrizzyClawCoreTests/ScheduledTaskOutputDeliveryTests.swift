import XCTest
import GrizzyClawCore

final class ScheduledTaskOutputDeliveryTests: XCTestCase {
    func testExtractOutputPathFromWriteResultsTo() {
        let message =
            "Execute a security audit of the system and write results to ~/Documents/Security.md in markdown format."
        XCTAssertEqual(
            ScheduledTaskOutputDelivery.extractOutputPath(from: message),
            "~/Documents/Security.md"
        )
    }

    func testExtractOutputPathFromSaveTo() {
        let message = "Save to /tmp/report.txt when done."
        XCTAssertEqual(
            ScheduledTaskOutputDelivery.extractOutputPath(from: message),
            "/tmp/report.txt"
        )
    }

    func testDeliverWritesWhenFileMissing() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let path = dir.appendingPathComponent("Security.md").path
        let message = "write results to \(path)"
        let content = "# Security Report\n\nAll clear."

        let outcome = ScheduledTaskOutputDelivery.deliverOutputIfRequested(message: message, content: content)
        XCTAssertEqual(outcome, .wrote(path: path))
        XCTAssertEqual(try String(contentsOfFile: path, encoding: .utf8), content)
    }

    func testDeliverSkipsWhenFileAlreadyHasContent() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let path = dir.appendingPathComponent("Security.md").path
        let existing = String(repeating: "x", count: 60)
        try existing.write(toFile: path, atomically: true, encoding: .utf8)

        let message = "write results to \(path)"
        let outcome = ScheduledTaskOutputDelivery.deliverOutputIfRequested(
            message: message,
            content: "new content"
        )
        XCTAssertEqual(outcome, .alreadyPresent(path: path))
        XCTAssertEqual(try String(contentsOfFile: path, encoding: .utf8), existing)
    }

    func testDeliverNotRequestedWithoutPath() {
        let outcome = ScheduledTaskOutputDelivery.deliverOutputIfRequested(
            message: "Run a security audit.",
            content: "done"
        )
        XCTAssertEqual(outcome, .notRequested)
    }
}
