import XCTest
@testable import GrizzyClawAgent

final class ChatSlashCommandsTests: XCTestCase {
    func testHelpIsLocal() {
        guard case .localHelp(let text) = ChatSlashCommands.resolve("/help") else {
            return XCTFail("expected localHelp")
        }
        XCTAssertTrue(text.contains("/model"))
        XCTAssertTrue(text.contains("/provider"))
    }

    func testSetModelAndProvider() {
        XCTAssertEqual(ChatSlashCommands.resolve("/model llama3.2"), .setModel("llama3.2"))
        XCTAssertEqual(ChatSlashCommands.resolve("/provider mlx"), .setProvider("mlx"))
        XCTAssertEqual(ChatSlashCommands.resolve("/model"), .showModel)
    }

    func testTogglesAndNew() {
        XCTAssertEqual(ChatSlashCommands.resolve("/simple"), .toggleCompact)
        XCTAssertEqual(ChatSlashCommands.resolve("/strict"), .toggleStrict)
        XCTAssertEqual(ChatSlashCommands.resolve("/new"), .newChat)
        XCTAssertEqual(ChatSlashCommands.resolve("/clear"), .clear)
    }

    func testRememberPrompt() {
        guard case .sendMessage(let text) = ChatSlashCommands.resolve("/remember I like dark mode") else {
            return XCTFail("expected sendMessage")
        }
        XCTAssertTrue(text.contains("dark mode"))
    }

    func testCatalogFilter() {
        let rows = ChatSlashCommands.filterCatalog(prefix: "/mo")
        XCTAssertTrue(rows.contains(where: { $0.cmd == "/model" }))
        XCTAssertFalse(rows.contains(where: { $0.cmd == "/help" }))
    }
}
