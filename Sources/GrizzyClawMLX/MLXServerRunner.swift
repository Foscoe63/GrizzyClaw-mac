import Foundation
import GrizzyClawAgent
import GrizzyClawCore

/// Standard MLX inference and model serving runner implementing `MLXInferenceServing`.
public final class MLXServerRunner: MLXInferenceServing, @unchecked Sendable {
    public static let shared = MLXServerRunner()

    public init() {}

    private func toChatMessages(_ messages: [LocalServerMessage]) -> [ChatMessage] {
        messages.map { msg in
            let role: ChatMessage.Role
            switch msg.role.lowercased() {
            case "system": role = .system
            case "assistant": role = .assistant
            case "tool": role = .tool
            default: role = .user
            }
            return ChatMessage(role: role, content: msg.content)
        }
    }

    public func generateCompletion(
        modelId: String,
        messages: [LocalServerMessage],
        temperature: Double,
        maxTokens: Int?,
        systemPrompt: String?,
        tools: [[String: Any]]?
    ) async throws -> String {
        let downloadRoot = GrizzyClawPaths.mlxModelsDirectory
        let params = MLXStreamParameters(
            providerId: "mlx",
            modelId: modelId,
            revision: "main",
            temperature: temperature,
            maxOutputTokens: maxTokens,
            systemPrompt: systemPrompt ?? "",
            downloadBaseDirectory: downloadRoot
        )

        let chatMessages = toChatMessages(messages)
        let stream = MLXStreamClient.stream(
            parameters: params,
            conversation: chatMessages,
            tools: tools
        )

        var accumulated = ""
        for try await chunk in stream {
            accumulated += chunk
        }
        return accumulated
    }

    public func streamCompletion(
        modelId: String,
        messages: [LocalServerMessage],
        temperature: Double,
        maxTokens: Int?,
        systemPrompt: String?,
        tools: [[String: Any]]?,
        onToken: @Sendable @escaping (String) -> Void
    ) async throws -> String {
        let downloadRoot = GrizzyClawPaths.mlxModelsDirectory
        let params = MLXStreamParameters(
            providerId: "mlx",
            modelId: modelId,
            revision: "main",
            temperature: temperature,
            maxOutputTokens: maxTokens,
            systemPrompt: systemPrompt ?? "",
            downloadBaseDirectory: downloadRoot
        )

        let chatMessages = toChatMessages(messages)
        let stream = MLXStreamClient.stream(
            parameters: params,
            conversation: chatMessages,
            tools: tools
        )

        var accumulated = ""
        for try await chunk in stream {
            accumulated += chunk
            onToken(chunk)
        }
        return accumulated
    }

    public func pullModel(
        modelId: String,
        onProgress: @Sendable @escaping (Double, String) -> Void
    ) async throws {
        let downloadRoot = GrizzyClawPaths.mlxModelsDirectory
        try await MLXModelPrefetch.prefetch(
            downloadBase: downloadRoot,
            modelId: modelId,
            revision: "main"
        ) { progress in
            let pct = progress.fractionCompleted
            let msg = "\(Int((pct * 100).rounded()))%"
            onProgress(pct, msg)
        }
    }

    public func deleteModel(
        modelId: String
    ) async throws -> Bool {
        let downloadRoot = GrizzyClawPaths.mlxModelsDirectory
        if let dir = CachedMLXHubRepoIds.localModelDirectory(downloadRoot: downloadRoot, repoId: modelId) {
            try FileManager.default.removeItem(at: dir)
            return true
        }

        // Also check direct org/repo path
        let parts = modelId.split(separator: "/")
        if parts.count == 2 {
            let direct = downloadRoot.appendingPathComponent(String(parts[0])).appendingPathComponent(String(parts[1]))
            if FileManager.default.fileExists(atPath: direct.path) {
                try FileManager.default.removeItem(at: direct)
                return true
            }
        }
        return false
    }
}
