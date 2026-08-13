import Foundation

/// Remote skill marketplace: catalog + authenticated rate/install + SKILL.md download.
public enum SkillMarketplaceClient {
    public struct Account: Equatable, Sendable {
        public var token: String
        public init(token: String) {
            self.token = token
        }
    }

    public enum ClientError: Error, LocalizedError, Equatable {
        case badURL
        case http(Int)
        case missingDownload
        case invalidBundle

        public var errorDescription: String? {
            switch self {
            case .badURL: return "Marketplace URL is invalid."
            case .http(let code): return "Marketplace HTTP \(code)."
            case .missingDownload: return "This skill has no download URL."
            case .invalidBundle: return "Downloaded skill is missing SKILL.md."
            }
        }
    }

    public static func fetchCatalog(baseURL: String, token: String? = nil) async throws -> [SkillMarketplaceEntry] {
        let url = try endpoint(baseURL, suffix: nil)
        var req = URLRequest(url: url)
        applyAuth(&req, token: token)
        let (data, response) = try await URLSession.shared.data(for: req)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw ClientError.http(http.statusCode)
        }
        return try SkillMarketplaceLoader.decodeCatalog(data)
    }

    public static func submitRating(
        baseURL: String,
        skillId: String,
        stars: Int,
        token: String?
    ) async throws {
        let url = try endpoint(baseURL, suffix: "ratings")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        applyAuth(&req, token: token)
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = [
            "skill_id": skillId,
            "stars": max(1, min(5, stars)),
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (_, response) = try await URLSession.shared.data(for: req)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw ClientError.http(http.statusCode)
        }
    }

    public static func submitInstall(
        baseURL: String,
        skillId: String,
        token: String?
    ) async throws {
        let url = try endpoint(baseURL, suffix: "installs")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        applyAuth(&req, token: token)
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["skill_id": skillId])
        let (_, response) = try await URLSession.shared.data(for: req)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw ClientError.http(http.statusCode)
        }
    }

    /// Downloads `download_url` into `~/Library/Application Support/GrizzyClaw/skills/<id>/SKILL.md`.
    @discardableResult
    public static func installBundle(
        entry: SkillMarketplaceEntry,
        destinationRoot: URL = GrizzyClawPaths.skillsDirectory,
        session: URLSession = .shared
    ) async throws -> URL {
        let raw = entry.downloadURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { throw ClientError.missingDownload }
        guard case .allowed(let url) = GrizzyOutboundHTTPURLPolicy.validateAgentHTTPURL(raw) else {
            throw ClientError.badURL
        }
        let (data, response) = try await session.data(from: url)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw ClientError.http(http.statusCode)
        }
        let text = String(data: data, encoding: .utf8) ?? ""
        guard text.localizedCaseInsensitiveContains("SKILL.md") || text.hasPrefix("---") || text.contains("# ") else {
            throw ClientError.invalidBundle
        }
        try GrizzyClawPaths.ensureSkillsDirectoryExists()
        let dir = destinationRoot.appendingPathComponent(entry.id, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let skillURL = dir.appendingPathComponent("SKILL.md")
        try data.write(to: skillURL, options: .atomic)
        _ = try? SkillMarketplaceStatsStore.recordInstall(skillId: entry.id)
        return skillURL
    }

    public static func endpoint(_ baseURL: String, suffix: String?) throws -> URL {
        let trimmed = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ClientError.badURL }
        var root = trimmed
        if root.hasSuffix("/") { root.removeLast() }
        if root.lowercased().hasSuffix(".json"), suffix == nil {
            guard case .allowed(let url) = GrizzyOutboundHTTPURLPolicy.validateAgentHTTPURL(root) else {
                throw ClientError.badURL
            }
            return url
        }
        if root.lowercased().hasSuffix(".json") {
            root = String(root.dropLast(5))
        }
        let path = suffix.map { "\(root)/\($0)" } ?? root
        guard case .allowed(let url) = GrizzyOutboundHTTPURLPolicy.validateAgentHTTPURL(path) else {
            throw ClientError.badURL
        }
        return url
    }

    private static func applyAuth(_ request: inout URLRequest, token: String?) {
        let t = token?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !t.isEmpty {
            request.setValue("Bearer \(t)", forHTTPHeaderField: "Authorization")
        }
    }
}
