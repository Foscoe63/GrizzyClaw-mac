import XCTest
@testable import GrizzyClawCore

final class LocalSetupWizardGateTests: XCTestCase {
    func testShowsWhenNotCompletedAndNoSessions() throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        XCTAssertTrue(LocalSetupWizardGate.shouldShow(userDefaults: defaults, sessionsDirectory: dir))
    }

    func testHidesWhenCompleted() throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        LocalSetupWizardGate.markCompleted(userDefaults: defaults)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        XCTAssertFalse(LocalSetupWizardGate.shouldShow(userDefaults: defaults, sessionsDirectory: dir))
    }

    func testHidesWhenSessionHistoryExists() throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try Data("[]".utf8).write(to: dir.appendingPathComponent("ws_gui_user.json"))

        XCTAssertFalse(LocalSetupWizardGate.shouldShow(userDefaults: defaults, sessionsDirectory: dir))
    }
}
