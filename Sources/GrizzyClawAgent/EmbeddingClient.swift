import Foundation
import GrizzyClawCore

/// OpenAI-compatible / Ollama embeddings for semantic memory search.
public enum EmbeddingClient {
    public struct Config: Sendable, Equatable {
        public var provider: String
        public var model: String
        public var endpoint: URL
        public var apiKey: String?

        public init(provider: String, model: String, endpoint: URL, apiKey: String? = nil) {
            self.provider = provider
            self.model = model
            self.endpoint = endpoint
            self.apiKey = apiKey
        }
    }

    public static func resolve(
        user: UserConfigSnapshot,
        workspace: WorkspaceRecord?,
        secrets: UserConfigSecrets
    ) -> Config? {
        let wsModel = workspace?.config?.string(forKey: "embedding_model")?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let model = (wsModel.isEmpty ? user.embeddingModel : wsModel)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !model.isEmpty else { return nil }

        let wsProvider = workspace?.config?.string(forKey: "embedding_provider")?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let provider = (wsProvider.isEmpty ? user.embeddingProvider : wsProvider)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let resolvedProvider = provider.isEmpty
            ? inferredProvider(from: user.defaultLlmProvider)
            : provider

        let wsURL = workspace?.config?.string(forKey: "embedding_url")?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let urlString = (wsURL.isEmpty ? user.embeddingUrl : wsURL)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let base = urlString.isEmpty ? defaultBaseURL(provider: resolvedProvider, user: user) : urlString
        guard let endpoint = embeddingsEndpoint(base: base, provider: resolvedProvider) else { return nil }

        return Config(
            provider: resolvedProvider,
            model: model,
            endpoint: endpoint,
            apiKey: apiKey(provider: resolvedProvider, secrets: secrets)
        )
    }

    public static func embed(_ text: String, config: Config) async throws -> [Float] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        var req = URLRequest(url: config.endpoint)
        req.httpMethod = "POST"
        req.timeoutInterval = 30
        req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        if let key = config.apiKey, !key.isEmpty {
            req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }
        let body: [String: Any]
        if config.provider == "ollama" {
            body = ["model": config.model, "prompt": trimmed]
        } else {
            body = ["model": config.model, "input": trimmed]
        }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            throw EmbeddingError.httpStatus(code)
        }
        return try parseEmbedding(data: data)
    }

    public static func parseEmbedding(data: Data) throws -> [Float] {
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw EmbeddingError.invalidResponse
        }
        if let arr = floatArray(obj["embedding"]) { return arr }
        if let nested = obj["embeddings"] as? [Any], let first = nested.first, let arr = floatArray(first) {
            return arr
        }
        if let dataArr = obj["data"] as? [[String: Any]],
           let first = dataArr.first,
           let arr = floatArray(first["embedding"])
        {
            return arr
        }
        throw EmbeddingError.invalidResponse
    }

    public enum EmbeddingError: Error, Sendable {
        case httpStatus(Int)
        case invalidResponse
    }

    static func inferredProvider(from defaultLLM: String) -> String {
        switch defaultLLM.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "openai", "openrouter": return "openai"
        case "lmstudio", "lmstudio_v1": return "lmstudio"
        case "custom": return "custom"
        default: return "ollama"
        }
    }

    static func defaultBaseURL(provider: String, user: UserConfigSnapshot) -> String {
        switch provider {
        case "openai":
            return "https://api.openai.com/v1"
        case "openrouter":
            return "https://openrouter.ai/api/v1"
        case "lmstudio", "lmstudio_v1":
            return user.lmstudioUrl
        case "custom":
            return user.customProviderUrl
        default:
            return user.ollamaUrl
        }
    }

    static func embeddingsEndpoint(base: String, provider: String) -> URL? {
        let trimmed = base.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if trimmed.hasSuffix("/embeddings") || trimmed.hasSuffix("/api/embeddings") {
            return URL(string: base)
        }
        if provider == "ollama" {
            return URL(string: trimmed + "/api/embeddings")
        }
        if trimmed.hasSuffix("/v1") {
            return URL(string: trimmed + "/embeddings")
        }
        return URL(string: trimmed + "/v1/embeddings")
    }

    private static func apiKey(provider: String, secrets: UserConfigSecrets) -> String? {
        switch provider {
        case "openai": return secrets.openaiApiKey
        case "openrouter": return secrets.openrouterApiKey
        case "lmstudio", "lmstudio_v1": return secrets.lmstudioApiKey ?? secrets.lmstudioV1ApiKey
        case "custom": return secrets.customProviderApiKey
        default: return nil
        }
    }

    private static func floatArray(_ value: Any?) -> [Float]? {
        if let doubles = value as? [Double] { return doubles.map { Float($0) } }
        if let floats = value as? [Float] { return floats }
        if let ints = value as? [Int] { return ints.map { Float($0) } }
        if let nums = value as? [NSNumber] { return nums.map { $0.floatValue } }
        return nil
    }
}

public enum MemoryEmbeddingIndexer {
    public static func ensureIndexed(
        facts: [MemoryFact],
        dbURL: URL,
        config: EmbeddingClient.Config,
        limit: Int = 32
    ) async {
        let ids = facts.map(\.id)
        let missing = Set((try? MemoryEmbeddingStore.missingFactIDs(among: ids, dbURL: dbURL)) ?? ids)
        for fact in facts.filter({ missing.contains($0.id) }).prefix(max(1, limit)) {
            let text = [fact.content, fact.context ?? ""].filter { !$0.isEmpty }.joined(separator: "\n")
            guard let vector = try? await EmbeddingClient.embed(text, config: config), !vector.isEmpty else { continue }
            try? MemoryEmbeddingStore.upsert(factId: fact.id, model: config.model, vector: vector, dbURL: dbURL)
        }
    }
}
