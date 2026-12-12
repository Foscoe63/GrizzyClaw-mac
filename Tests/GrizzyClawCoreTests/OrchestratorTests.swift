import XCTest
@testable import GrizzyClawCore

final class OrchestratorConfigurationStoreTests: XCTestCase {
    private var tempHome: URL!

    override func setUp() {
        super.setUp()
        tempHome = FileManager.default.temporaryDirectory.appendingPathComponent("orch-\(UUID().uuidString)")
        GrizzyClawPaths.homeOverride = tempHome
        GrizzyClawPaths.resetHomeCacheForTests()
        OrchestratorConfigurationStore.resetCacheForTests()
    }

    override func tearDown() {
        OrchestratorConfigurationStore.resetCacheForTests()
        GrizzyClawPaths.homeOverride = nil
        GrizzyClawPaths.resetHomeCacheForTests()
        try? FileManager.default.removeItem(at: tempHome)
        super.tearDown()
    }

    func testRoundTripIdentityAndDelegation() throws {
        var cfg = OrchestratorConfiguration.default
        cfg.displayName = "Jarvis"
        cfg.systemPrompt = "Be brief."
        cfg.temperature = 0.4
        cfg.spawnableWorkspaceIDs = ["abc123"]
        cfg.spawnPermission = .alwaysAllow
        OrchestratorConfigurationStore.save(cfg)

        OrchestratorConfigurationStore.resetCacheForTests()
        let loaded = OrchestratorConfigurationStore.load()
        XCTAssertEqual(loaded.effectiveDisplayName, "Jarvis")
        XCTAssertEqual(loaded.systemPrompt, "Be brief.")
        XCTAssertEqual(loaded.temperature, 0.4)
        XCTAssertEqual(loaded.spawnableWorkspaceIDs, ["abc123"])
        XCTAssertEqual(loaded.spawnPermission, .alwaysAllow)
        XCTAssertTrue(FileManager.default.fileExists(atPath: GrizzyClawPaths.orchestratorJSON.path))
    }

    func testSeedExistingWorkspacesOnce() {
        _ = OrchestratorConfigurationStore.seedExistingWorkspacesIfNeeded(["a", "b"])
        _ = OrchestratorConfigurationStore.unregisterWorkspaceFromSpawnPool(id: "a")
        _ = OrchestratorConfigurationStore.seedExistingWorkspacesIfNeeded(["a", "b", "c"])
        let cfg = OrchestratorConfigurationStore.load()
        XCTAssertFalse(cfg.spawnableWorkspaceIDs.contains("a"))
        XCTAssertTrue(cfg.spawnableWorkspaceIDs.contains("b"))
        XCTAssertFalse(cfg.spawnableWorkspaceIDs.contains("c"))
        XCTAssertTrue(cfg.didSeedExistingWorkspaces)
    }

    func testRegisterWorkspaceJoinsPool() {
        OrchestratorConfigurationStore.registerWorkspaceInSpawnPool(id: "new1")
        XCTAssertTrue(OrchestratorConfigurationStore.load().allowsSpawn(workspaceId: "new1"))
    }

    func testLenientDecodeIgnoresUnknownPermission() throws {
        try GrizzyClawPaths.ensureUserDataDirectoryExists()
        let json = """
        {"displayName":"X","spawnPermission":"not_a_real_policy","budgets":{"maxParallelSpawns":2}}
        """
        try json.write(to: GrizzyClawPaths.orchestratorJSON, atomically: true, encoding: .utf8)
        OrchestratorConfigurationStore.resetCacheForTests()
        let cfg = OrchestratorConfigurationStore.load()
        XCTAssertEqual(cfg.displayName, "X")
        XCTAssertEqual(cfg.spawnPermission, .ask)
        XCTAssertEqual(cfg.budgets.maxParallelSpawns, 2)
    }
}

final class OrchestratorInspectAndConfigTests: XCTestCase {
    private var tempHome: URL!

    override func setUp() {
        super.setUp()
        tempHome = FileManager.default.temporaryDirectory.appendingPathComponent("orch-insp-\(UUID().uuidString)")
        GrizzyClawPaths.homeOverride = tempHome
        GrizzyClawPaths.resetHomeCacheForTests()
        OrchestratorConfigurationStore.resetCacheForTests()
        OrchestratorSystemPromptBuilder.resetCacheForTests()
    }

    override func tearDown() {
        OrchestratorConfigurationStore.resetCacheForTests()
        OrchestratorSystemPromptBuilder.resetCacheForTests()
        GrizzyClawPaths.homeOverride = nil
        GrizzyClawPaths.resetHomeCacheForTests()
        try? FileManager.default.removeItem(at: tempHome)
        super.tearDown()
    }

    func testInspectStatusOk() {
        let payload = OrchestratorInspectService.handle(arguments: ["action": "status"])
        XCTAssertEqual(payload["ok"] as? Bool, true)
        XCTAssertNotNil(payload["orchestrator"])
        XCTAssertNotNil(payload["app"])
    }

    func testInspectListRejectsUnknownScope() {
        let payload = OrchestratorInspectService.handle(arguments: ["action": "list", "scope": "nope"])
        XCTAssertEqual(payload["ok"] as? Bool, false)
    }

    func testHelpTopicsIncludeOrchestrator() {
        XCTAssertNotNil(OrchestratorHelpCatalog.topic(idOrTitle: "orchestrator"))
        XCTAssertNotNil(OrchestratorHelpCatalog.topic(idOrTitle: "Delegation"))
        XCTAssertEqual(OrchestratorHelpCatalog.listTopics().count, OrchestratorHelpCatalog.topics.count)
    }

    func testConfigPlanDoesNotWrite() throws {
        let parsed = try OrchestratorConfigPatch.parseAndValidate(yaml: "theme: Nord\nmax_tokens: 4096\n")
        XCTAssertEqual(Set(parsed.changeSummaries), ["max_tokens", "theme"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: GrizzyClawPaths.configYAML.path))
    }

    func testConfigRejectsSecrets() {
        XCTAssertThrowsError(try OrchestratorConfigPatch.parseAndValidate(yaml: "openai_api_key: sk-secret\n")) { error in
            XCTAssertTrue(error.localizedDescription.lowercased().contains("secret")
                || error.localizedDescription.lowercased().contains("api_key"))
        }
    }

    func testConfigRejectsUnknownKeyWithHint() {
        XCTAssertThrowsError(try OrchestratorConfigPatch.parseAndValidate(yaml: "theem: Dark\n")) { error in
            XCTAssertTrue(error.localizedDescription.contains("theme"), error.localizedDescription)
        }
    }

    func testConfigApplyWritesOrchestratorName() throws {
        let parsed = try OrchestratorConfigPatch.parseAndValidate(yaml: "orchestrator:\n  name: Friday\n")
        try OrchestratorConfigPatch.persist(parsed)
        XCTAssertEqual(OrchestratorConfigurationStore.load().effectiveDisplayName, "Friday")
    }

    func testSystemPromptIncludesInspectAndSpawn() {
        var cfg = OrchestratorConfiguration.default
        cfg.displayName = "Jarvis"
        cfg.spawnableWorkspaceIDs = ["ws1"]
        let prompt = OrchestratorSystemPromptBuilder.render(configuration: cfg)
        XCTAssertTrue(prompt.contains("Jarvis"))
        XCTAssertTrue(prompt.contains("grizzyclaw.inspect"))
        XCTAssertTrue(prompt.contains("spawn_subagent"))
        XCTAssertTrue(prompt.contains("ws1"))
    }

    func testSpawnPolicyDeniesEmptyPool() {
        let cfg = OrchestratorConfiguration.default
        let result = OrchestratorSpawnPolicy.admit(workspaceId: "x", activeSpawnCount: 0, configuration: cfg)
        guard case .failure(.emptyPool) = result else {
            XCTFail("expected emptyPool, got \(result)")
            return
        }
    }

    func testSpawnPolicyAllowsListedWorkspace() {
        var cfg = OrchestratorConfiguration.default
        cfg.spawnableWorkspaceIDs = ["ws1"]
        cfg.ramSafetyPreflightEnabled = false
        let result = OrchestratorSpawnPolicy.admit(workspaceId: "ws1", activeSpawnCount: 0, configuration: cfg)
        guard case .success(let resolution) = result else {
            XCTFail("expected success, got \(result)")
            return
        }
        XCTAssertEqual(resolution.workspaceId, "ws1")
    }

    func testSpawnPolicyRespectsParallelLimit() {
        var cfg = OrchestratorConfiguration.default
        cfg.spawnableWorkspaceIDs = ["ws1"]
        cfg.ramSafetyPreflightEnabled = false
        cfg.budgets.maxParallelSpawns = 1
        let result = OrchestratorSpawnPolicy.admit(workspaceId: "ws1", activeSpawnCount: 1, configuration: cfg)
        guard case .failure(.parallelLimit(1)) = result else {
            XCTFail("expected parallelLimit, got \(result)")
            return
        }
    }
}
