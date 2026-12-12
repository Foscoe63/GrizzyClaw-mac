import SQLite3
import XCTest
@testable import GrizzyClawCore

final class GrizzyClawPathsTests: XCTestCase {
    func testMigratesLegacyHomeIntoApplicationSupport() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("gc-paths-\(UUID().uuidString)")
        let legacy = root.appendingPathComponent("legacy", isDirectory: true)
        let dest = root.appendingPathComponent("as", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: legacy, withIntermediateDirectories: true)
        try "name: Grizzy\n".write(to: legacy.appendingPathComponent("config.yaml"), atomically: true, encoding: .utf8)

        let resolved = GrizzyClawPaths.migrateLegacyHomeIfNeeded(legacy: legacy, destination: dest)
        XCTAssertEqual(resolved, dest)
        XCTAssertTrue(FileManager.default.fileExists(atPath: dest.appendingPathComponent("config.yaml").path))
        XCTAssertTrue(
            FileManager.default.fileExists(atPath: legacy.appendingPathComponent("MIGRATED_TO_APPLICATION_SUPPORT.txt").path)
        )
    }

    func testHomeOverrideBypassesApplicationSupport() {
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("gc-home-\(UUID().uuidString)")
        GrizzyClawPaths.homeOverride = temp
        defer {
            GrizzyClawPaths.homeOverride = nil
            GrizzyClawPaths.resetHomeCacheForTests()
        }
        XCTAssertEqual(GrizzyClawPaths.userDataDirectory, temp)
        XCTAssertEqual(GrizzyClawPaths.configYAML.lastPathComponent, "config.yaml")
    }
}

final class MemoryVectorIndexTests: XCTestCase {
    func testSearchRanksNearestAfterGraphUpsert() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("vec-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let dbURL = dir.appendingPathComponent("m.sqlite")
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open_v2(dbURL.path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil), SQLITE_OK)
        sqlite3_close(db)

        try MemoryVectorIndex.upsert(factId: "a", model: "t", vector: [1, 0, 0], dbURL: dbURL)
        try MemoryVectorIndex.upsert(factId: "b", model: "t", vector: [0.95, 0.05, 0], dbURL: dbURL)
        try MemoryVectorIndex.upsert(factId: "c", model: "t", vector: [0, 1, 0], dbURL: dbURL)

        let hits = try MemoryVectorIndex.search(query: [1, 0, 0], dbURL: dbURL, limit: 2, minScore: 0.4)
        XCTAssertEqual(hits.first?.factId, "a")
        XCTAssertEqual(hits.map(\.factId).contains("c"), false)
    }
}

final class AWSEventStreamTests: XCTestCase {
    func testRoundTripTextEvent() throws {
        let payload = Data(#"{"delta":{"text":"Hi"}}"#.utf8)
        let encoded = AWSEventStream.encode(
            headers: [":event-type": "contentBlockDelta", ":message-type": "event"],
            payload: payload
        )
        let parser = AWSEventStream.Parser()
        parser.append(encoded)
        let messages = try parser.drain()
        XCTAssertEqual(messages.count, 1)
        XCTAssertEqual(messages[0].eventType, "contentBlockDelta")
        XCTAssertEqual(String(data: messages[0].payload, encoding: .utf8), #"{"delta":{"text":"Hi"}}"#)
    }
}

final class SkillMarketplaceClientTests: XCTestCase {
    func testEndpointKeepsJSONCatalog() throws {
        let url = try SkillMarketplaceClient.endpoint("https://example.com/catalog.json", suffix: nil)
        XCTAssertEqual(url.absoluteString, "https://example.com/catalog.json")
    }

    func testEndpointAppendsRatings() throws {
        let url = try SkillMarketplaceClient.endpoint("https://example.com/v1/marketplace", suffix: "ratings")
        XCTAssertTrue(url.absoluteString.hasSuffix("/ratings"))
    }

    func testDecodeDownloadURL() throws {
        let json = """
        [{"id":"demo","name":"Demo","description":"d","enabled_skills_add":[],"download_url":"https://example.com/SKILL.md","author":"Ada","version":"1.2"}]
        """
        let entries = try SkillMarketplaceLoader.decodeCatalog(Data(json.utf8))
        XCTAssertEqual(entries.first?.downloadURL, "https://example.com/SKILL.md")
        XCTAssertEqual(entries.first?.author, "Ada")
        XCTAssertEqual(entries.first?.version, "1.2")
    }
}
