import XCTest
@testable import GrizzyClawAgent

final class ToolApprovalSessionStateTests: XCTestCase {
    func testResetForgetsAlwaysAllowedPairs() {
        let state = ToolApprovalSessionState()
        state.alwaysAllowedPairs.insert("grizzyclaw|shell_exec")
        XCTAssertFalse(ToolApprovalPolicy.requiresApproval(
            server: "grizzyclaw", tool: "shell_exec", arguments: ["command": "touch x"],
            skipSafeCommands: true, alwaysAllowedPairs: state.alwaysAllowedPairs))
        state.reset()
        XCTAssertTrue(state.alwaysAllowedPairs.isEmpty)
        XCTAssertTrue(ToolApprovalPolicy.requiresApproval(
            server: "grizzyclaw", tool: "shell_exec", arguments: ["command": "touch x"],
            skipSafeCommands: true, alwaysAllowedPairs: state.alwaysAllowedPairs))
    }
}
