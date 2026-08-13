import XCTest
import GrizzyClawCore
@testable import GrizzyClawWorkspaceUI

final class WorkspaceToolAllowlistKeyTests: XCTestCase {
    func testCompositeKeyUsesUnitSeparator() {
        XCTAssertEqual(
            WorkspaceToolAllowlistKey.composite(server: "ddg-search", tool: "search"),
            "ddg-search\u{1E}search"
        )
    }

    func testToolSwitchMapDefaultsTrueWithoutCap() {
        let discovered = [
            "grizzyclaw": [MCPToolDescriptor(name: "now", description: "time")],
            "grizzyclaw_air": [MCPToolDescriptor(name: "search.search", description: "web")],
        ]
        let map = WorkspaceToolAllowlistKey.toolSwitchMap(discovered: discovered, capPairs: nil)
        XCTAssertEqual(map.count, 2)
        XCTAssertTrue(map["grizzyclaw\u{1E}now"] ?? false)
        XCTAssertTrue(map["grizzyclaw_air\u{1E}search.search"] ?? false)
    }

    func testToolSwitchMapRespectsCapPairs() {
        let discovered = [
            "grizzyclaw": [
                MCPToolDescriptor(name: "now", description: "time"),
                MCPToolDescriptor(name: "open_path", description: "path"),
            ],
        ]
        let map = WorkspaceToolAllowlistKey.toolSwitchMap(
            discovered: discovered,
            capPairs: [("grizzyclaw", "now")]
        )
        XCTAssertTrue(map["grizzyclaw\u{1E}now"] ?? false)
        XCTAssertFalse(map["grizzyclaw\u{1E}open_path"] ?? true)
    }

    func testDiscoveredToolsFromAllowlistPairsSkipsEmptyAndSorts() {
        let pairs = [
            ("server-b", "zeta"),
            ("", "ignored"),
            ("server-b", "alpha"),
            ("server-a", "mid"),
        ]
        let dict = WorkspaceToolAllowlistKey.discoveredToolsFromAllowlistPairs(pairs)
        XCTAssertEqual(dict["server-b"]?.map(\.name), ["alpha", "zeta"])
        XCTAssertEqual(dict["server-a"]?.map(\.name), ["mid"])
        XCTAssertNil(dict[""])
    }
}

@MainActor
final class WorkspaceToolDiscoveryBootstrapTests: XCTestCase {
    func testSeedIfNeededSeedsFirstPartyCatalogAndSchedulesRefresh() {
        let workspaceId = "bootstrap-test-\(UUID().uuidString)"
        var discovered: [String: [MCPToolDescriptor]] = [:]
        var switches: [String: Bool] = [:]
        var expanded = Set<String>()
        var refreshes = 0

        WorkspaceToolDiscoveryBootstrap.seedIfNeeded(
            workspaceId: workspaceId,
            persistedCap: nil,
            discoveredTools: &discovered,
            toolSwitchOn: &switches,
            expandedToolServers: &expanded,
            scheduleFullRefresh: { refreshes += 1 }
        )

        XCTAssertFalse(discovered.isEmpty)
        XCTAssertNotNil(discovered[GrizzyClawAirFirstPartyToolCatalog.airServerName])
        XCTAssertTrue(GrizzyClawAirFirstPartyToolCatalog.cacheIncludesFirstPartyCatalog(discovered))
        XCTAssertFalse(switches.isEmpty)
        XCTAssertTrue(switches.values.allSatisfy { $0 })
        XCTAssertEqual(expanded.count, 1)
        XCTAssertEqual(refreshes, 1, "empty cache should request a remote probe")
    }

    func testSeedIfNeededIsIdempotentAfterSeeding() {
        let workspaceId = "bootstrap-idempotent-\(UUID().uuidString)"
        var discovered: [String: [MCPToolDescriptor]] = [:]
        var switches: [String: Bool] = [:]
        var expanded = Set<String>()
        var refreshes = 0

        WorkspaceToolDiscoveryBootstrap.seedIfNeeded(
            workspaceId: workspaceId,
            persistedCap: nil,
            discoveredTools: &discovered,
            toolSwitchOn: &switches,
            expandedToolServers: &expanded,
            scheduleFullRefresh: { refreshes += 1 }
        )

        let before = discovered
        WorkspaceToolDiscoveryBootstrap.seedIfNeeded(
            workspaceId: workspaceId,
            persistedCap: nil,
            discoveredTools: &discovered,
            toolSwitchOn: &switches,
            expandedToolServers: &expanded,
            scheduleFullRefresh: { refreshes += 1 }
        )

        XCTAssertEqual(refreshes, 1, "second call should return early")
        XCTAssertEqual(discovered, before)
    }
}
