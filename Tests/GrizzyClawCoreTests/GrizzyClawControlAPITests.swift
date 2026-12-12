import XCTest
@testable import GrizzyClawCore

final class GrizzyClawControlAPITests: XCTestCase {
    func testHealth() {
        let r = GrizzyClawControlAPI.handle(ControlHTTPRequest(method: "GET", path: "/health"))
        XCTAssertEqual(r.status, 200)
        XCTAssertTrue(r.body.contains("grizzyclaw"))
    }

    func testOpenAPI() {
        let r = GrizzyClawControlAPI.handle(ControlHTTPRequest(method: "GET", path: "/v1/openapi.json"))
        XCTAssertEqual(r.status, 200)
        XCTAssertTrue(r.body.contains("workspaces"))
        XCTAssertTrue(r.body.contains("/v1/chat"))
    }

    func testTools() {
        let r = GrizzyClawControlAPI.handle(ControlHTTPRequest(method: "GET", path: "/v1/tools"))
        XCTAssertEqual(r.status, 200)
        XCTAssertTrue(r.body.contains("todo") || r.body.contains("tools"))
    }

    func testMemoryRequiresWorkspace() {
        let r = GrizzyClawControlAPI.handle(ControlHTTPRequest(method: "GET", path: "/v1/memory"))
        XCTAssertEqual(r.status, 400)
    }

    func testChatBodyParse() {
        let data = #"{"workspace_id":"ws1","message":"hi"}"#.data(using: .utf8)
        let parsed = GrizzyClawControlAPI.parseChatBody(data)
        XCTAssertEqual(parsed?.workspaceId, "ws1")
        XCTAssertEqual(parsed?.message, "hi")
    }

    func testChatMissingBodyIs400() {
        let r = GrizzyClawControlAPI.handle(
            ControlHTTPRequest(method: "POST", path: "/v1/chat", body: Data("{}".utf8))
        )
        XCTAssertEqual(r.status, 400)
    }

    func testChatWithoutHandlerIs503() {
        GrizzyClawControlAPI.setChatHandler(nil)
        let data = #"{"workspace_id":"ws1","message":"hi"}"#.data(using: .utf8)
        let r = GrizzyClawControlAPI.handle(ControlHTTPRequest(method: "POST", path: "/v1/chat", body: data))
        XCTAssertEqual(r.status, 503)
    }

    func testChatAsyncHandlerReturnsReply() async {
        GrizzyClawControlAPI.setChatHandler { workspaceId, _, message in
            "echo:\(workspaceId):\(message)"
        }
        defer { GrizzyClawControlAPI.setChatHandler(nil) }
        let data = #"{"workspace_id":"ws1","message":"hello","user_id":"u1"}"#.data(using: .utf8)
        let r = await GrizzyClawControlAPI.handleAsync(
            ControlHTTPRequest(method: "POST", path: "/v1/chat", body: data)
        )
        XCTAssertEqual(r.status, 200)
        XCTAssertTrue(r.body.contains("echo:ws1:hello"))
    }

    func testMethodNotAllowed() {
        let r = GrizzyClawControlAPI.handle(ControlHTTPRequest(method: "PUT", path: "/health"))
        XCTAssertEqual(r.status, 405)
    }
}
