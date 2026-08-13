import Foundation

/// One curated marketplace row (Python `DEFAULT_SKILL_MARKETPLACE` / `skill_marketplace.json`).
public struct SkillMarketplaceEntry: Identifiable, Sendable, Equatable {
    public let id: String
    public let name: String
    public let description: String
    public let enabledSkillsAdd: [String]
    public let averageRating: Double
    public let ratingCount: Int
    public let installCount: Int
    public let author: String
    public let version: String
    public let downloadURL: String

    public init(
        id: String,
        name: String,
        description: String,
        enabledSkillsAdd: [String],
        averageRating: Double = 0,
        ratingCount: Int = 0,
        installCount: Int = 0,
        author: String = "",
        version: String = "",
        downloadURL: String = ""
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.enabledSkillsAdd = enabledSkillsAdd
        self.averageRating = averageRating
        self.ratingCount = ratingCount
        self.installCount = installCount
        self.author = author
        self.version = version
        self.downloadURL = downloadURL
    }
}

private struct RawMarketplaceFile: Decodable {
    let id: String?
    let name: String?
    let description: String?
    let enabled_skills_add: [String]?
    let average_rating: Double?
    let rating_count: Int?
    let install_count: Int?
    let author: String?
    let version: String?
    let download_url: String?
}

/// Loads the same sources as Python `load_skill_marketplace` / `WorkspaceManager.get_skill_marketplace`.
public enum SkillMarketplaceLoader {
    private static let builtIn: [SkillMarketplaceEntry] = [
        .init(id: "code-review", name: "Code review", description: "Review and improve code quality.", enabledSkillsAdd: ["code_review"]),
        .init(id: "create-rule", name: "Create Cursor rule", description: "Create or update .cursor rules and AGENTS.md.", enabledSkillsAdd: ["create-rule"]),
        .init(id: "create-skill", name: "Create Agent Skill", description: "Author Cursor Agent Skills (SKILL.md).", enabledSkillsAdd: ["create-skill"]),
        .init(id: "update-cursor-settings", name: "Update Cursor settings", description: "Modify editor/settings.json.", enabledSkillsAdd: ["update-cursor-settings"]),
    ]

    public static func load(skillMarketplacePathFromConfig: String, remoteURL: String = "") throws -> [SkillMarketplaceEntry] {
        let trimmed = skillMarketplacePathFromConfig.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            let p = (trimmed as NSString).expandingTildeInPath
            if FileManager.default.fileExists(atPath: p) {
                return try decodeAndDedupe(URL(fileURLWithPath: p))
            }
        }
        let u = GrizzyClawPaths.skillMarketplaceJSON
        if FileManager.default.fileExists(atPath: u.path) {
            return try decodeAndDedupe(u)
        }
        return applyStats(dedupe(builtIn))
    }

    public static func decodeCatalog(_ data: Data) throws -> [SkillMarketplaceEntry] {
        let raw = try JSONDecoder().decode([RawMarketplaceFile].self, from: data)
        var entries: [SkillMarketplaceEntry] = []
        for r in raw {
            let id = (r.id ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let name = (r.name ?? r.id ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let add = r.enabled_skills_add ?? []
            if id.isEmpty { continue }
            entries.append(
                SkillMarketplaceEntry(
                    id: id,
                    name: name.isEmpty ? id : name,
                    description: (r.description ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                    enabledSkillsAdd: add,
                    averageRating: r.average_rating ?? 0,
                    ratingCount: r.rating_count ?? 0,
                    installCount: r.install_count ?? 0,
                    author: (r.author ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                    version: (r.version ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                    downloadURL: (r.download_url ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                )
            )
        }
        return dedupe(entries)
    }

    public static func merge(local: [SkillMarketplaceEntry], remote: [SkillMarketplaceEntry]) -> [SkillMarketplaceEntry] {
        var byId: [String: SkillMarketplaceEntry] = [:]
        for entry in local { byId[entry.id] = entry }
        for entry in remote {
            if var existing = byId[entry.id] {
                existing = SkillMarketplaceEntry(
                    id: existing.id,
                    name: existing.name.isEmpty ? entry.name : existing.name,
                    description: existing.description.isEmpty ? entry.description : existing.description,
                    enabledSkillsAdd: existing.enabledSkillsAdd.isEmpty ? entry.enabledSkillsAdd : existing.enabledSkillsAdd,
                    averageRating: existing.ratingCount > 0 ? existing.averageRating : entry.averageRating,
                    ratingCount: existing.ratingCount > 0 ? existing.ratingCount : entry.ratingCount,
                    installCount: max(existing.installCount, entry.installCount),
                    author: existing.author.isEmpty ? entry.author : existing.author,
                    version: existing.version.isEmpty ? entry.version : existing.version,
                    downloadURL: existing.downloadURL.isEmpty ? entry.downloadURL : existing.downloadURL
                )
                byId[entry.id] = existing
            } else {
                byId[entry.id] = entry
            }
        }
        return applyStats(dedupe(Array(byId.values)))
    }

    public static func fetchRemote(urlString: String, token: String? = nil) async throws -> [SkillMarketplaceEntry] {
        try await SkillMarketplaceClient.fetchCatalog(baseURL: urlString, token: token)
    }

    private static func decodeAndDedupe(_ url: URL) throws -> [SkillMarketplaceEntry] {
        let data = try Data(contentsOf: url)
        return applyStats(try decodeCatalog(data))
    }

    private static func dedupe(_ items: [SkillMarketplaceEntry]) -> [SkillMarketplaceEntry] {
        var seenIds = Set<String>()
        var seenNames = Set<String>()
        var out: [SkillMarketplaceEntry] = []
        for e in items {
            let eid = e.id.trimmingCharacters(in: .whitespacesAndNewlines)
            let nk = SkillNameNormalizer.normalize(e.name)
            if !eid.isEmpty, seenIds.contains(eid) { continue }
            if !nk.isEmpty, seenNames.contains(nk) { continue }
            if !eid.isEmpty { seenIds.insert(eid) }
            if !nk.isEmpty { seenNames.insert(nk) }
            out.append(e)
        }
        return out
    }

    private static func applyStats(_ entries: [SkillMarketplaceEntry]) -> [SkillMarketplaceEntry] {
        let stats = SkillMarketplaceStatsStore.load()
        return entries.map { $0.withStats(stats[$0.id]) }
    }
}
