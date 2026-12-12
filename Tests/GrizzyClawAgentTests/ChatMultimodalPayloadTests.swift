import XCTest
@testable import GrizzyClawAgent

final class ChatMultimodalPayloadTests: XCTestCase {
    func testOpenAIContentTextOnlyWhenNoImages() {
        let content = ChatMultimodalPayload.openAIContent(text: "hello", imagePaths: [])
        XCTAssertEqual(content as? String, "hello")
    }

    func testOpenAIContentBuildsImageParts() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let path = dir.appendingPathComponent("dot.png").path
        let png: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
        try Data(png).write(to: URL(fileURLWithPath: path))

        let content = ChatMultimodalPayload.openAIContent(text: "see this", imagePaths: [path])
        let parts = try XCTUnwrap(content as? [[String: Any]])
        XCTAssertEqual(parts.count, 2)
        XCTAssertEqual(parts[0]["type"] as? String, "text")
        XCTAssertEqual(parts[1]["type"] as? String, "image_url")
    }

    func testAnthropicContentBuildsImageBlock() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let path = dir.appendingPathComponent("dot.png").path
        let png: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
        try Data(png).write(to: URL(fileURLWithPath: path))

        let blocks = ChatMultimodalPayload.anthropicBlocks(text: "look", imagePaths: [path])
        XCTAssertEqual(blocks.count, 2)
        XCTAssertEqual(blocks[0]["type"] as? String, "text")
        XCTAssertEqual(blocks[1]["type"] as? String, "image")
        let source = try XCTUnwrap(blocks[1]["source"] as? [String: Any])
        XCTAssertEqual(source["type"] as? String, "base64")
        XCTAssertEqual(source["media_type"] as? String, "image/png")
    }

    func testLMStudioV1InputBuildsImageParts() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let path = dir.appendingPathComponent("dot.png").path
        let png: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
        try Data(png).write(to: URL(fileURLWithPath: path))

        let input = ChatMultimodalPayload.lmStudioV1Input(text: "describe", imagePaths: [path])
        let parts = try XCTUnwrap(input as? [[String: Any]])
        XCTAssertEqual(parts.count, 2)
        XCTAssertEqual(parts[0]["type"] as? String, "message")
        XCTAssertEqual(parts[0]["content"] as? String, "describe")
        XCTAssertEqual(parts[1]["type"] as? String, "image")
        XCTAssertTrue((parts[1]["data_url"] as? String)?.hasPrefix("data:image/png;base64,") == true)
    }

    func testLMStudioV1InputTextOnlyWhenNoImages() {
        let input = ChatMultimodalPayload.lmStudioV1Input(text: "hello", imagePaths: [])
        XCTAssertEqual(input as? String, "hello")
    }
}
