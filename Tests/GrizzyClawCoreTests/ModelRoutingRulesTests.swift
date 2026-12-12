import XCTest
@testable import GrizzyClawCore

final class ModelRoutingRulesTests: XCTestCase {
    private func rule(_ build: (inout ModelRoutingRule) -> Void = { _ in }) -> ModelRoutingRule {
        var r = ModelRoutingRule(name: "r", targetProvider: "openai", targetModel: "gpt")
        build(&r)
        return r
    }

    func testDisabledOrIncompleteTargetNeverMatches() {
        XCTAssertFalse(rule { $0.enabled = false }.matches(prompt: "x", workspaceId: "w", tokenEstimate: 1))
        XCTAssertFalse(rule { $0.targetModel = "" }.matches(prompt: "x", workspaceId: "w", tokenEstimate: 1))
    }

    func testKeywordsAreCaseInsensitive() {
        let r = rule { $0.matchKeywords = ["Refactor"] }
        XCTAssertTrue(r.matches(prompt: "please REFACTOR this", workspaceId: "w", tokenEstimate: 1))
        XCTAssertFalse(r.matches(prompt: "hello", workspaceId: "w", tokenEstimate: 1))
    }

    func testInvalidRegexDoesNotMatch() {
        let r = rule { $0.matchRegex = "(" }
        XCTAssertFalse(r.matches(prompt: "(", workspaceId: "w", tokenEstimate: 1))
    }

    func testWorkspaceAndTokenBounds() {
        let r = rule { $0.matchWorkspaceIds = ["a"]; $0.minTokenEstimate = 10; $0.maxTokenEstimate = 20 }
        XCTAssertTrue(r.matches(prompt: "", workspaceId: "a", tokenEstimate: 15))
        XCTAssertFalse(r.matches(prompt: "", workspaceId: "b", tokenEstimate: 15))
        XCTAssertFalse(r.matches(prompt: "", workspaceId: "a", tokenEstimate: 5))
        XCTAssertFalse(r.matches(prompt: "", workspaceId: "a", tokenEstimate: 25))
    }

    func testFirstMatchWins() {
        var a = rule { $0.matchKeywords = ["go"] }; a.name = "first"
        var b = rule { $0.matchKeywords = ["go"] }; b.name = "second"
        let m = ModelRoutingEngine.evaluate(rules: [a, b], prompt: "go", workspaceId: "w", conversationTokenEstimate: 1)
        XCTAssertEqual(m?.ruleName, "first")
        XCTAssertNil(ModelRoutingEngine.evaluate(rules: [], prompt: "go", workspaceId: "w", conversationTokenEstimate: 1))
    }
}

final class DocumentIndexerChunkingTests: XCTestCase {
    func testEmptyTextYieldsNoChunks() {
        XCTAssertTrue(DocumentIndexer.chunkText("  \n ", sourceFile: "f").isEmpty)
    }

    func testShortTextIsSingleChunk() {
        let c = DocumentIndexer.chunkText("hello world", sourceFile: "f")
        XCTAssertEqual(c.count, 1)
        XCTAssertEqual(c[0].chunkIndex, 0)
    }

    func testLongTextSplitsWithSequentialIndexes() {
        let text = String(repeating: "word ", count: 2000)
        let c = DocumentIndexer.chunkText(text, sourceFile: "f", targetTokens: 100, overlapTokens: 10)
        XCTAssertGreaterThan(c.count, 1)
        XCTAssertEqual(c.map(\.chunkIndex), Array(0..<c.count))
    }

    func testSha256KnownVector() {
        XCTAssertEqual(DocumentIndexer.sha256(of: Data("abc".utf8)),
                       "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }
}
