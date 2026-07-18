import XCTest
@testable import GrizzyClawCore

final class CachedMLXHubRepoIdsTests: XCTestCase {
    private var tempDir: URL!

    override func setUp() async throws {
        try await super.setUp()
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: tempDir)
        try await super.tearDown()
    }

    func testListsSwiftHubLayoutWhenConfigPresent() throws {
        let modelDir = tempDir
            .appendingPathComponent("models", isDirectory: true)
            .appendingPathComponent("mlx-community", isDirectory: true)
            .appendingPathComponent("Llama-3.2-3B-Instruct-4bit", isDirectory: true)
        try FileManager.default.createDirectory(at: modelDir, withIntermediateDirectories: true)
        try "{\n}".write(to: modelDir.appendingPathComponent("config.json"), atomically: true, encoding: .utf8)

        let ids = CachedMLXHubRepoIds.listRepoIds(downloadRoot: tempDir)
        XCTAssertEqual(ids, ["mlx-community/Llama-3.2-3B-Instruct-4bit"])
        XCTAssertNotNil(
            CachedMLXHubRepoIds.localModelDirectory(
                downloadRoot: tempDir,
                repoId: "mlx-community/Llama-3.2-3B-Instruct-4bit"
            )
        )
    }

    func testSkipsEmptyModelFolders() throws {
        let empty = tempDir
            .appendingPathComponent("models", isDirectory: true)
            .appendingPathComponent("org", isDirectory: true)
            .appendingPathComponent("empty-repo", isDirectory: true)
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        XCTAssertEqual(CachedMLXHubRepoIds.listRepoIds(downloadRoot: tempDir), [])
    }
}
