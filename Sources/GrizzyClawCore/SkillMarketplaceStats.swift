import Foundation

public struct SkillMarketplaceStats: Codable, Equatable, Sendable {
    public var ratingSum: Double
    public var ratingCount: Int
    public var installCount: Int

    public init(ratingSum: Double = 0, ratingCount: Int = 0, installCount: Int = 0) {
        self.ratingSum = ratingSum
        self.ratingCount = ratingCount
        self.installCount = installCount
    }

    public var averageRating: Double {
        guard ratingCount > 0 else { return 0 }
        return ratingSum / Double(ratingCount)
    }
}

public enum SkillMarketplaceStatsStore {
    public static func load(url: URL = GrizzyClawPaths.skillMarketplaceStatsJSON) -> [String: SkillMarketplaceStats] {
        guard FileManager.default.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([String: SkillMarketplaceStats].self, from: data)
        else { return [:] }
        return decoded
    }

    public static func save(_ stats: [String: SkillMarketplaceStats], url: URL = GrizzyClawPaths.skillMarketplaceStatsJSON) throws {
        try GrizzyClawPaths.ensureUserDataDirectoryExists()
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try enc.encode(stats).write(to: url, options: .atomic)
    }

    public static func rate(skillId: String, stars: Int, url: URL = GrizzyClawPaths.skillMarketplaceStatsJSON) throws -> SkillMarketplaceStats {
        let clamped = max(1, min(5, stars))
        var all = load(url: url)
        var current = all[skillId] ?? SkillMarketplaceStats()
        current.ratingSum += Double(clamped)
        current.ratingCount += 1
        all[skillId] = current
        try save(all, url: url)
        return current
    }

    public static func recordInstall(skillId: String, url: URL = GrizzyClawPaths.skillMarketplaceStatsJSON) throws -> SkillMarketplaceStats {
        var all = load(url: url)
        var current = all[skillId] ?? SkillMarketplaceStats()
        current.installCount += 1
        all[skillId] = current
        try save(all, url: url)
        return current
    }
}

extension SkillMarketplaceEntry {
    public func withStats(_ stats: SkillMarketplaceStats?) -> SkillMarketplaceEntry {
        SkillMarketplaceEntry(
            id: id,
            name: name,
            description: description,
            enabledSkillsAdd: enabledSkillsAdd,
            averageRating: stats?.averageRating ?? 0,
            ratingCount: stats?.ratingCount ?? 0,
            installCount: stats?.installCount ?? 0
        )
    }
}
