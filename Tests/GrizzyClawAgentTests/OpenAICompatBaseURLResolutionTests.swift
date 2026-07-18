import XCTest
@testable import GrizzyClawAgent

final class OpenAICompatBaseURLResolutionTests: XCTestCase {
    func testEmptyWorkspaceUsesGlobal() {
        let url = OpenAICompatBaseURLResolution.resolve(
            workspace: nil,
            global: "http://192.168.1.20:8001/v1"
        )
        XCTAssertEqual(url, "http://192.168.1.20:8001/v1")
    }

    func testTemplateLocalhostWorkspaceYieldsToGlobalLan() {
        let url = OpenAICompatBaseURLResolution.resolve(
            workspace: "http://localhost:8000/v1",
            global: "http://192.168.1.20:8001/v1"
        )
        XCTAssertEqual(url, "http://192.168.1.20:8001/v1")
    }

    func testExplicitWorkspaceLanWins() {
        let url = OpenAICompatBaseURLResolution.resolve(
            workspace: "http://192.168.1.30:9000/v1",
            global: "http://192.168.1.20:8001/v1"
        )
        XCTAssertEqual(url, "http://192.168.1.30:9000/v1")
    }

    func testExplicitWorkspaceLocalhostWinsOverGlobalLan() {
        let url = OpenAICompatBaseURLResolution.resolve(
            workspace: "http://127.0.0.1:8000/v1",
            global: "http://192.168.1.20:8001/v1"
        )
        XCTAssertEqual(url, "http://127.0.0.1:8000/v1")
    }

    func testBothDefaultLocalhostUsesWorkspaceString() {
        let url = OpenAICompatBaseURLResolution.resolve(
            workspace: "http://localhost:8000/v1",
            global: "http://localhost:8000/v1"
        )
        XCTAssertEqual(url, "http://localhost:8000/v1")
    }

    func testLmStudioTemplateLocalhostYieldsToGlobalLan() {
        let url = OpenAICompatBaseURLResolution.resolveLmStudioOpenAICompat(
            workspace: "http://localhost:1234/v1",
            global: "http://192.168.1.176:1234/v1"
        )
        XCTAssertEqual(url, "http://192.168.1.176:1234/v1")
    }

    func testLmStudioV1InheritsOpenAICompatLanWhenV1StillDefault() {
        let url = OpenAICompatBaseURLResolution.resolveLmStudioV1Base(
            workspace: nil,
            global: "http://localhost:1234",
            globalOpenAICompat: "http://192.168.1.176:1234/v1"
        )
        XCTAssertEqual(url, "http://192.168.1.176:1234")
    }
}
