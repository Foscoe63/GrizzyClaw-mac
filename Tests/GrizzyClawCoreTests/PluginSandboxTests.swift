import XCTest
@testable import GrizzyClawCore

final class PluginSandboxTests: XCTestCase {
    func testSanitizePluginId() {
        XCTAssertEqual(PluginSandbox.sanitizePluginId("osaurus.time"), "osaurus.time")
        XCTAssertFalse(PluginSandbox.sanitizePluginId("../evil").contains(".."))
        XCTAssertFalse(PluginSandbox.sanitizePluginId("../evil").contains("/"))
    }

    func testRejectsUnsafeArguments() {
        XCTAssertFalse(PluginSandbox.isSafeArgument("a;rm -rf /"))
        XCTAssertTrue(PluginSandbox.isSafeArgument("--json"))
    }

    func testResolvesDylibTarget() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try Data().write(to: dir.appendingPathComponent("demo.dylib"))
        let target = try PluginSandbox.resolve(pluginId: "demo", pluginsRoot: dir)
        guard case .dylib(let url) = target else {
            return XCTFail("expected dylib target")
        }
        XCTAssertTrue(url.path.hasSuffix("demo.dylib"))
        XCTAssertThrowsError(try PluginSandbox.resolveExecutable(pluginId: "demo", pluginsRoot: dir)) { error in
            guard case PluginSandbox.SandboxError.dylibHostMissing = error else {
                return XCTFail("expected dylibHostMissing, got \(error)")
            }
        }
    }

    func testRunEchoCLI() throws {
        let echo = URL(fileURLWithPath: "/bin/echo")
        guard FileManager.default.isExecutableFile(atPath: echo.path) else {
            throw XCTSkip("/bin/echo missing")
        }
        let result = try PluginSandbox.runCLI(executable: echo, arguments: ["hello-plugin"])
        XCTAssertEqual(result.exitCode, 0)
        XCTAssertTrue(result.stdout.contains("hello-plugin"))
    }
}

final class SkillEditorStoreTests: XCTestCase {
    func testSaveLoadBumpDelete() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let doc = SkillDocument(
            id: "review",
            name: "Code review",
            description: "Review diffs",
            version: "1.0.0",
            markdown: "# Review\nBe thorough."
        )
        try SkillEditorStore.save(doc, root: root)
        let loaded = try SkillEditorStore.load(id: "review", root: root)
        XCTAssertEqual(loaded.name, "Code review")
        XCTAssertEqual(SkillEditorStore.bumpVersion(loaded.version), "1.0.1")
        let listed = try SkillEditorStore.list(at: root)
        XCTAssertEqual(listed.count, 1)
        try SkillEditorStore.delete(id: "review", root: root)
        XCTAssertTrue(try SkillEditorStore.list(at: root).isEmpty)
    }

    func testParseFrontMatter() {
        let md = """
        ---
        name: Demo
        version: 2.0.0
        ---
        Body
        """
        let parsed = SkillEditorStore.parseFrontMatter(md)
        XCTAssertEqual(parsed["name"], "Demo")
        XCTAssertEqual(parsed["version"], "2.0.0")
    }
}

final class SkillMarketplaceStatsTests: XCTestCase {
    func testRateAndInstall() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("stats-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let rated = try SkillMarketplaceStatsStore.rate(skillId: "code-review", stars: 5, url: url)
        XCTAssertEqual(rated.ratingCount, 1)
        XCTAssertEqual(rated.averageRating, 5, accuracy: 0.01)
        let installed = try SkillMarketplaceStatsStore.recordInstall(skillId: "code-review", url: url)
        XCTAssertEqual(installed.installCount, 1)
    }
}

final class UsageTelemetryStoreTests: XCTestCase {
    func testAppendAndBreakdown() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("usage-\(UUID().uuidString).jsonl")
        defer { try? FileManager.default.removeItem(at: url) }
        UsageTelemetryStore.append(
            UsageTelemetryEvent(providerId: "openai", model: "gpt-4o", promptTokens: 10, completionTokens: 20, totalTokens: 30, estimatedCostUSD: 0.01),
            url: url
        )
        UsageTelemetryStore.append(
            UsageTelemetryEvent(providerId: "openai", model: "gpt-4o", promptTokens: 5, completionTokens: 5, totalTokens: 10, estimatedCostUSD: 0.02),
            url: url
        )
        UsageTelemetryStore.append(
            UsageTelemetryEvent(providerId: "gemini", model: "gemini-2.0-flash", promptTokens: 3, completionTokens: 4, totalTokens: 7),
            url: url
        )
        let events = UsageTelemetryStore.loadRecent(url: url)
        XCTAssertEqual(events.count, 3)
        let rows = UsageTelemetryStore.breakdown(events: events)
        XCTAssertEqual(rows.first?.providerId, "openai")
        XCTAssertEqual(rows.first?.totalTokens, 40)
    }
}

final class GrizzyClawLogExportTests: XCTestCase {
    func testExportCreatesFile() throws {
        GrizzyClawLog.info("p2-p6 log export test")
        let dest = FileManager.default.temporaryDirectory.appendingPathComponent("export-\(UUID().uuidString).log")
        defer { try? FileManager.default.removeItem(at: dest) }
        try GrizzyClawLog.exportLog(to: dest)
        XCTAssertTrue(FileManager.default.fileExists(atPath: dest.path))
        let text = try String(contentsOf: dest, encoding: .utf8)
        XCTAssertFalse(text.isEmpty)
    }
}
