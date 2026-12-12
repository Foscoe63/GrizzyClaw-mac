import XCTest
@testable import GrizzyClawMLX

final class MLXSessionStoreTests: XCTestCase {
    typealias E = MLXSessionStore.Entry

    private let base: [E] = [
        E(role: "user", text: "hi"),
        E(role: "assistant", text: "hello"),
    ]

    func testNewUserMessageContinues() {
        let full = base + [E(role: "user", text: "next")]
        XCTAssertEqual(MLXSessionStore.consumedCount(transcript: base, full: full), 2)
    }

    func testWhitespaceDifferencesAreIgnored() {
        let full = [E(role: "user", text: " hi "), E(role: "assistant", text: "hello\n"), E(role: "user", text: "x")]
        XCTAssertEqual(MLXSessionStore.consumedCount(transcript: base, full: full), 2)
    }

    func testToolResultsAfterToolCallContinue() {
        let transcript = [E(role: "user", text: "ls"), E(role: "assistant", text: "", calls: ["list_directory"])]
        let full = transcript + [E(role: "tool", text: "a b"), E(role: "tool", text: "c")]
        XCTAssertEqual(MLXSessionStore.consumedCount(transcript: transcript, full: full), 2)
    }

    func testDifferentToolCallsDoNotMatch() {
        let transcript = [E(role: "user", text: "ls"), E(role: "assistant", text: "", calls: ["read_file"])]
        let full = [E(role: "user", text: "ls"), E(role: "assistant", text: "", calls: ["list_directory"]),
                    E(role: "tool", text: "x")]
        XCTAssertNil(MLXSessionStore.consumedCount(transcript: transcript, full: full))
    }

    func testEditedOrTrimmedHistoryDoesNotMatch() {
        let trimmed = [E(role: "assistant", text: "hello"), E(role: "user", text: "next")]
        XCTAssertNil(MLXSessionStore.consumedCount(transcript: base, full: trimmed))
        XCTAssertNil(MLXSessionStore.consumedCount(transcript: base, full: base))
        XCTAssertNil(MLXSessionStore.consumedCount(transcript: [], full: base))
    }

    func testPendingMessageMustBeUserOrTool() {
        let full = base + [E(role: "assistant", text: "again")]
        XCTAssertNil(MLXSessionStore.consumedCount(transcript: base, full: full))
    }
}
