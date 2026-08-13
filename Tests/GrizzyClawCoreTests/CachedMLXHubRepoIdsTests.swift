import XCTest
@testable import GrizzyClawCore

final class CachedMLXHubRepoIdsTests: XCTestCase {
    private var tempDir: URL!

    private func writeMinimalMLXConfig(at modelDir: URL) throws {
        try FileManager.default.createDirectory(at: modelDir, withIntermediateDirectories: true)
        try #"{"model_type":"llama"}"#.write(
            to: modelDir.appendingPathComponent("config.json"),
            atomically: true,
            encoding: .utf8
        )
    }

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
        try writeMinimalMLXConfig(at: modelDir)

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

    func testListsFlatOrgRepoLayout() throws {
        let modelDir = tempDir
            .appendingPathComponent("mlx-community", isDirectory: true)
            .appendingPathComponent("Qwen3-4B-4bit", isDirectory: true)
        try writeMinimalMLXConfig(at: modelDir)

        let ids = CachedMLXHubRepoIds.listRepoIds(downloadRoot: tempDir)
        XCTAssertEqual(ids, ["mlx-community/Qwen3-4B-4bit"])
        XCTAssertNotNil(
            CachedMLXHubRepoIds.localModelDirectory(
                downloadRoot: tempDir,
                repoId: "mlx-community/Qwen3-4B-4bit"
            )
        )
    }

    func testListsSingleModelRootAsLocalRepoId() throws {
        let modelDir = tempDir.appendingPathComponent("MyLocalModel", isDirectory: true)
        try writeMinimalMLXConfig(at: modelDir)

        let ids = CachedMLXHubRepoIds.listRepoIds(downloadRoot: modelDir)
        XCTAssertEqual(ids, ["local/MyLocalModel"])
        XCTAssertNotNil(
            CachedMLXHubRepoIds.localModelDirectory(
                downloadRoot: modelDir,
                repoId: "local/MyLocalModel"
            )
        )
    }

    func testListsImmediateChildModelFoldersAsLocalRepoIds() throws {
        let child = tempDir.appendingPathComponent("on-disk-model", isDirectory: true)
        try writeMinimalMLXConfig(at: child)

        let ids = CachedMLXHubRepoIds.listRepoIds(downloadRoot: tempDir)
        XCTAssertEqual(ids, ["local/on-disk-model"])
        XCTAssertNotNil(
            CachedMLXHubRepoIds.localModelDirectory(
                downloadRoot: tempDir,
                repoId: "local/on-disk-model"
            )
        )
    }

    func testSkipsInvalidConfigJson() throws {
        let modelDir = tempDir
            .appendingPathComponent("mlx-community", isDirectory: true)
            .appendingPathComponent("broken", isDirectory: true)
        try FileManager.default.createDirectory(at: modelDir, withIntermediateDirectories: true)
        try "{\n}".write(to: modelDir.appendingPathComponent("config.json"), atomically: true, encoding: .utf8)
        XCTAssertEqual(CachedMLXHubRepoIds.listRepoIds(downloadRoot: tempDir), [])
        XCTAssertEqual(CachedMLXHubRepoIds.validateModelFolder(directory: modelDir), .missingModelType)
    }

    func testDetectsGitLFSPointerConfig() throws {
        let modelDir = tempDir.appendingPathComponent("lfs-model", isDirectory: true)
        try FileManager.default.createDirectory(at: modelDir, withIntermediateDirectories: true)
        let pointer = """
        version https://git-lfs.github.com/spec/v1
        oid sha256:deadbeef
        size 123
        """
        try pointer.write(to: modelDir.appendingPathComponent("config.json"), atomically: true, encoding: .utf8)
        XCTAssertEqual(CachedMLXHubRepoIds.validateModelFolder(directory: modelDir), .gitLFSPointer)
        XCTAssertEqual(CachedMLXHubRepoIds.listRepoIds(downloadRoot: tempDir), [])
    }

    func testInfersHubRepoIdFromSnapshotPath() throws {
        let snapshot = tempDir
            .appendingPathComponent("hub", isDirectory: true)
            .appendingPathComponent("models--mlx-community--Qwen3-4B-4bit", isDirectory: true)
            .appendingPathComponent("snapshots", isDirectory: true)
            .appendingPathComponent("abc123", isDirectory: true)
        try writeMinimalMLXConfig(at: snapshot)
        XCTAssertEqual(
            CachedMLXHubRepoIds.inferHubRepoId(from: snapshot),
            "mlx-community/Qwen3-4B-4bit"
        )
    }
}
