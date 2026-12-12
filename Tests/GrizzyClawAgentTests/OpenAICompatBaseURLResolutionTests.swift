import XCTest
@testable import GrizzyClawAgent
import GrizzyClawCore

final class OpenAICompatBaseURLResolutionTests: XCTestCase {
    func testEmptyWorkspaceUsesGlobal() {
        let url = OpenAICompatBaseURLResolution.resolve(
            workspace: nil,
            global: "http://192.168.1.20:8001/v1"
        )
        XCTAssertEqual(url, "http://192.168.1.20:8001/v1")
    }

    func testTemplateLocalhostWorkspaceYieldsToGlobalLan() {
        let url = OpenAICompatBaseURLResolution.resolve(
            workspace: "http://localhost:8000/v1",
            global: "http://192.168.1.20:8001/v1"
        )
        XCTAssertEqual(url, "http://192.168.1.20:8001/v1")
    }

    func testExplicitWorkspaceLanWins() {
        let url = OpenAICompatBaseURLResolution.resolve(
            workspace: "http://192.168.1.30:9000/v1",
            global: "http://192.168.1.20:8001/v1"
        )
        XCTAssertEqual(url, "http://192.168.1.30:9000/v1")
    }

    func testExplicitWorkspaceLocalhostWinsOverGlobalLan() {
        let url = OpenAICompatBaseURLResolution.resolve(
            workspace: "http://127.0.0.1:8000/v1",
            global: "http://192.168.1.20:8001/v1"
        )
        XCTAssertEqual(url, "http://127.0.0.1:8000/v1")
    }

    func testBothDefaultLocalhostUsesWorkspaceString() {
        let url = OpenAICompatBaseURLResolution.resolve(
            workspace: "http://localhost:8000/v1",
            global: "http://localhost:8000/v1"
        )
        XCTAssertEqual(url, "http://localhost:8000/v1")
    }

    func testLmStudioTemplateLocalhostYieldsToGlobalLan() {
        let url = OpenAICompatBaseURLResolution.resolveLmStudioOpenAICompat(
            workspace: "http://localhost:1234/v1",
            global: "http://192.168.1.176:1234/v1"
        )
        XCTAssertEqual(url, "http://192.168.1.176:1234/v1")
    }

    func testLmStudioCustomDefaultUsedWhenGlobalEmpty() {
        let url = OpenAICompatBaseURLResolution.resolveLmStudioOpenAICompat(
            workspace: nil,
            global: "",
            defaultBase: "http://192.168.1.176:1234/v1"
        )
        XCTAssertEqual(url, "http://192.168.1.176:1234/v1")
    }

    func testLmStudioWorkspaceTemplateDefaultYieldsToGlobalWithCustomDefault() {
        // Workspace still holds the built-in localhost template value; user default + global are LAN → LAN wins.
        let url = OpenAICompatBaseURLResolution.resolveLmStudioOpenAICompat(
            workspace: "http://localhost:1234/v1",
            global: "http://10.0.0.5:1234/v1",
            defaultBase: "http://192.168.1.176:1234/v1"
        )
        XCTAssertEqual(url, "http://10.0.0.5:1234/v1")
    }

    func testEffectiveLmStudioOpenAICompatDefault() {
        XCTAssertEqual(
            OpenAICompatBaseURLResolution.effectiveLmStudioOpenAICompatDefault("http://192.168.1.176:1234/v1"),
            "http://192.168.1.176:1234/v1"
        )
        XCTAssertEqual(
            OpenAICompatBaseURLResolution.effectiveLmStudioOpenAICompatDefault("   "),
            OpenAICompatBaseURLResolution.defaultLmStudioOpenAICompatBase
        )
        XCTAssertEqual(
            OpenAICompatBaseURLResolution.effectiveLmStudioOpenAICompatDefault(nil),
            OpenAICompatBaseURLResolution.defaultLmStudioOpenAICompatBase
        )
    }

    func testLmStudioV1InheritsOpenAICompatLanWhenV1StillDefault() {
        let url = OpenAICompatBaseURLResolution.resolveLmStudioV1Base(
            workspace: nil,
            global: "http://localhost:1234",
            globalOpenAICompat: "http://192.168.1.176:1234/v1"
        )
        XCTAssertEqual(url, "http://192.168.1.176:1234")
    }

    func testInheritableWhenWorkspaceMatchesPreviousGlobal() {
        XCTAssertTrue(
            OpenAICompatBaseURLResolution.isInheritableWorkspaceURL(
                workspace: "http://192.168.1.176:1234/v1",
                comparedTo: "http://192.168.1.176:1234/v1",
                defaultBase: OpenAICompatBaseURLResolution.defaultLmStudioOpenAICompatBase
            )
        )
        XCTAssertFalse(
            OpenAICompatBaseURLResolution.isInheritableWorkspaceURL(
                workspace: "http://192.168.1.30:9000/v1",
                comparedTo: "http://192.168.1.176:1234/v1",
                defaultBase: OpenAICompatBaseURLResolution.defaultLmStudioOpenAICompatBase
            )
        )
    }

    func testPropagateClearsStaleWorkspaceLanMatchingPreviousGlobal() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("workspaces.json")

        let ws = WorkspaceRecord.makeNew(
            id: "default",
            name: "Default",
            description: nil,
            icon: "🤖",
            color: "#007AFF",
            order: 0,
            config: .object([
                "lmstudio_url": .string("http://192.168.1.176:1234/v1"),
                "lmstudio_v1_url": .string("http://192.168.1.176:1234"),
            ]),
            isDefault: true
        )
        try WorkspaceIndexLoader.save(
            WorkspacesFile(activeWorkspaceId: "default", baselineWorkspaceId: "default", workspaces: [ws]),
            to: url
        )

        let removed = try OpenAICompatBaseURLResolution.propagateGlobalProviderURLChanges(
            [
                .init(
                    configKey: "lmstudio_url",
                    previous: "http://192.168.1.176:1234/v1",
                    current: "http://10.0.0.5:1234/v1",
                    defaultBase: OpenAICompatBaseURLResolution.defaultLmStudioOpenAICompatBase
                ),
                .init(
                    configKey: "lmstudio_v1_url",
                    previous: "http://192.168.1.176:1234",
                    current: "http://10.0.0.5:1234",
                    defaultBase: OpenAICompatBaseURLResolution.defaultLmStudioV1Base
                ),
            ],
            workspacesURL: url
        )
        XCTAssertEqual(removed, 2)

        let loaded = try WorkspaceIndexLoader.loadFile(from: url)
        let cfg = loaded.workspaces[0].config
        XCTAssertNil(cfg?.string(forKey: "lmstudio_url"))
        XCTAssertNil(cfg?.string(forKey: "lmstudio_v1_url"))
        XCTAssertEqual(
            OpenAICompatBaseURLResolution.resolveLmStudioOpenAICompat(
                workspace: cfg?.string(forKey: "lmstudio_url"),
                global: "http://10.0.0.5:1234/v1"
            ),
            "http://10.0.0.5:1234/v1"
        )
    }
}
