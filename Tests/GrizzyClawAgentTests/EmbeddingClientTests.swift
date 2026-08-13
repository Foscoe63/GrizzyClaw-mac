import XCTest
@testable import GrizzyClawAgent
import GrizzyClawCore

final class EmbeddingClientTests: XCTestCase {
    func testParseOpenAIEmbeddingPayload() throws {
        let json = """
        {"data":[{"embedding":[0.1,0.2,0.3],"index":0}],"model":"text-embedding-3-small"}
        """.data(using: .utf8)!
        let vec = try EmbeddingClient.parseEmbedding(data: json)
        XCTAssertEqual(vec, [0.1, 0.2, 0.3])
    }

    func testParseOllamaEmbeddingPayload() throws {
        let json = """
        {"embedding":[1,2,3]}
        """.data(using: .utf8)!
        let vec = try EmbeddingClient.parseEmbedding(data: json)
        XCTAssertEqual(vec, [1, 2, 3])
    }

    func testResolveRequiresModel() {
        let user = UserConfigSnapshot(
            parsing: [:],
            configPath: URL(fileURLWithPath: "/tmp/grizzy-test-config.yaml")
        )
        XCTAssertNil(EmbeddingClient.resolve(user: user, workspace: nil, secrets: .empty))
    }

    func testResolveOllamaEndpoint() {
        let user = UserConfigSnapshot(
            parsing: [
                "embedding_model": "nomic-embed-text",
                "embedding_provider": "ollama",
                "ollama_url": "http://localhost:11434",
            ],
            configPath: URL(fileURLWithPath: "/tmp/grizzy-test-config.yaml")
        )
        let config = EmbeddingClient.resolve(user: user, workspace: nil, secrets: .empty)
        XCTAssertEqual(config?.model, "nomic-embed-text")
        XCTAssertEqual(config?.provider, "ollama")
        XCTAssertEqual(config?.endpoint.absoluteString, "http://localhost:11434/api/embeddings")
    }

    func testEmbeddingsEndpointOpenAI() {
        let url = EmbeddingClient.embeddingsEndpoint(base: "https://api.openai.com/v1", provider: "openai")
        XCTAssertEqual(url?.absoluteString, "https://api.openai.com/v1/embeddings")
    }
}
