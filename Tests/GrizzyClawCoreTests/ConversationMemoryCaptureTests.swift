import XCTest
@testable import GrizzyClawCore

final class ConversationMemoryCaptureTests: XCTestCase {
    private var tempDir: URL!

    override func setUp() async throws {
        try await super.setUp()
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: tempDir)
        try await super.tearDown()
    }

    func testExtractsRememberAndPreferences() {
        let remember = ConversationMemoryCapture.candidates(from: "Remember that I like dark mode")
        XCTAssertEqual(remember.count, 1)
        XCTAssertEqual(remember.first?.layer, .identity)
        XCTAssertEqual(remember.first?.category, "preferences")
        XCTAssertTrue(remember.first?.content.localizedCaseInsensitiveContains("dark mode") == true)

        let prefer = ConversationMemoryCapture.candidates(from: "I prefer espresso over drip")
        XCTAssertEqual(prefer.first?.layer, .identity)

        let name = ConversationMemoryCapture.candidates(from: "My name is Alex")
        XCTAssertEqual(name.first?.identityKey, "name")
        XCTAssertTrue(name.first?.content.contains("Alex") == true)

        let pinned = ConversationMemoryCapture.candidates(from: "Remember the deploy window is Friday night")
        XCTAssertEqual(pinned.first?.layer, .pinned)
    }

    func testSkipsGreetingsAndQuestions() {
        XCTAssertTrue(ConversationMemoryCapture.candidates(from: "hi").isEmpty)
        XCTAssertTrue(ConversationMemoryCapture.candidates(from: "What's the weather in Boston?").isEmpty)
        XCTAssertTrue(ConversationMemoryCapture.candidates(from: "ok").isEmpty)
        XCTAssertTrue(ConversationMemoryCapture.candidates(from: "TOOL_CALL = {}").isEmpty)
    }

    func testPersistCreatesDatabaseAndBothStores() throws {
        let dbURL = tempDir.appendingPathComponent("workspace_mem.db")
        XCTAssertFalse(FileManager.default.fileExists(atPath: dbURL.path))
        let ws = try decodeWorkspace(id: "mem", memoryFile: dbURL.path)
        let userId = SessionPersistence.defaultUserId

        let stored = try ConversationMemoryCapture.persistExplicit(
            content: "I prefer dark mode",
            userId: userId,
            workspace: ws
        )
        XCTAssertEqual(stored, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: dbURL.path))

        let hybrid = try HybridMemoryStore.listFacts(userId: userId, dbURL: dbURL)
        XCTAssertEqual(hybrid.count, 1)
        let legacy = try WorkspaceMemorySQLite.listMemories(userId: userId, limit: 10, category: nil, dbURL: dbURL)
        XCTAssertEqual(legacy.count, 1)
    }

    func testIngestHonorsMemoryEnabledAndScheduledUser() throws {
        let dbURL = tempDir.appendingPathComponent("disabled.db")
        let disabled = try decodeWorkspace(
            id: "off",
            memoryFile: dbURL.path,
            memoryEnabled: false
        )
        ConversationMemoryCapture.ingestUserUtterance(
            "I prefer dark mode",
            userId: SessionPersistence.defaultUserId,
            workspace: disabled
        )
        XCTAssertFalse(FileManager.default.fileExists(atPath: dbURL.path))

        let enabledURL = tempDir.appendingPathComponent("scheduled.db")
        let enabled = try decodeWorkspace(id: "on", memoryFile: enabledURL.path)
        ConversationMemoryCapture.ingestUserUtterance(
            "I prefer dark mode",
            userId: "scheduled_task_abc",
            workspace: enabled
        )
        XCTAssertFalse(FileManager.default.fileExists(atPath: enabledURL.path))
    }

    func testForgetMatchingRemovesFacts() throws {
        let dbURL = tempDir.appendingPathComponent("forget.db")
        let ws = try decodeWorkspace(id: "forget", memoryFile: dbURL.path)
        let userId = SessionPersistence.defaultUserId
        _ = try ConversationMemoryCapture.persistExplicit(
            content: "I prefer dark mode",
            userId: userId,
            workspace: ws
        )
        let removed = try ConversationMemoryCapture.forgetMatching(
            query: "dark mode",
            userId: userId,
            workspace: ws
        )
        XCTAssertGreaterThanOrEqual(removed, 1)
        XCTAssertTrue(try HybridMemoryStore.listFacts(userId: userId, dbURL: dbURL).isEmpty)
    }

    func testEnsureReadyCreatesSchema() throws {
        let dbURL = tempDir.appendingPathComponent("ready.db")
        try WorkspaceMemoryDatabase.ensureReady(at: dbURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: dbURL.path))
        let summary = try WorkspaceMemorySQLite.loadSummary(userId: "gui_user", dbURL: dbURL)
        XCTAssertEqual(summary.totalItems, 0)
        let hybrid = try HybridMemoryStore.summary(userId: "gui_user", dbURL: dbURL)
        XCTAssertEqual(hybrid.totalFacts, 0)
    }

    private func decodeWorkspace(id: String, memoryFile: String, memoryEnabled: Bool = true) throws -> WorkspaceRecord {
        let payload: [String: Any] = [
            "id": id,
            "name": "Test",
            "config": [
                "memory_file": memoryFile,
                "memory_enabled": memoryEnabled,
            ],
        ]
        let data = try JSONSerialization.data(withJSONObject: payload)
        return try JSONDecoder().decode(WorkspaceRecord.self, from: data)
    }
}
