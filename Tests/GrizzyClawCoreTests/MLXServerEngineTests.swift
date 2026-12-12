import XCTest
@testable import GrizzyClawCore

private struct MockInference: MLXInferenceServing {
    var reply: String = "hello"
    var fail = false

    func generateCompletion(modelId: String, messages: [LocalServerMessage], temperature: Double,
                            maxTokens: Int?, systemPrompt: String?, tools: [[String: Any]]?) async throws -> String {
        if fail { throw NSError(domain: "mock", code: 1, userInfo: [NSLocalizedDescriptionKey: "boom"]) }
        return reply
    }
    func streamCompletion(modelId: String, messages: [LocalServerMessage], temperature: Double,
                          maxTokens: Int?, systemPrompt: String?, tools: [[String: Any]]?,
                          onToken: @Sendable @escaping (String) -> Void) async throws -> String {
        onToken(reply); return reply
    }
    func pullModel(modelId: String, onProgress: @Sendable @escaping (Double, String) -> Void) async throws {}
    func deleteModel(modelId: String) async throws -> Bool { false }
}

final class MLXServerEngineTests: XCTestCase {
    override func tearDown() {
        GrizzyClawMLXServerEngine.setDelegate(nil)
        super.tearDown()
    }

    private func json(_ s: String) -> Data { Data(s.utf8) }
    private func object(_ r: ControlHTTPResponse) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: Data(r.body.utf8)) as? [String: Any]) ?? [:]
    }

    func testVersionAndModelList() {
        XCTAssertEqual(GrizzyClawMLXServerEngine.handleOllamaVersion().status, 200)
        let list = GrizzyClawMLXServerEngine.handleListModels()
        XCTAssertEqual(list.status, 200)
        XCTAssertEqual(object(list)["object"] as? String, "list")
    }

    func testUnknownModelIs404() {
        XCTAssertEqual(GrizzyClawMLXServerEngine.handleGetModel(id: "no/such-model-xyz").status, 404)
    }

    func testChatRejectsInvalidBodyAndMissingMessages() async {
        let a = await GrizzyClawMLXServerEngine.handleChatCompletions(body: nil)
        XCTAssertEqual(a.status, 400)
        let b = await GrizzyClawMLXServerEngine.handleChatCompletions(body: json("{\"model\":\"m\"}"))
        XCTAssertEqual(b.status, 400)
    }

    func testChatWithoutDelegateIs503() async {
        GrizzyClawMLXServerEngine.setDelegate(nil)
        let r = await GrizzyClawMLXServerEngine.handleChatCompletions(
            body: json("{\"messages\":[{\"role\":\"user\",\"content\":\"hi\"}]}"))
        XCTAssertEqual(r.status, 503)
    }

    func testChatWithDelegateReturnsCompletion() async {
        GrizzyClawMLXServerEngine.setDelegate(MockInference(reply: "pong"))
        let r = await GrizzyClawMLXServerEngine.handleChatCompletions(
            body: json("{\"model\":\"m\",\"messages\":[{\"role\":\"user\",\"content\":\"ping\"}]}"))
        XCTAssertEqual(r.status, 200)
        let choices = object(r)["choices"] as? [[String: Any]]
        let msg = choices?.first?["message"] as? [String: Any]
        XCTAssertEqual(msg?["content"] as? String, "pong")
    }

    func testChatDelegateFailureIs500() async {
        GrizzyClawMLXServerEngine.setDelegate(MockInference(fail: true))
        let r = await GrizzyClawMLXServerEngine.handleChatCompletions(
            body: json("{\"messages\":[{\"role\":\"user\",\"content\":\"x\"}]}"))
        XCTAssertEqual(r.status, 500)
    }
}
