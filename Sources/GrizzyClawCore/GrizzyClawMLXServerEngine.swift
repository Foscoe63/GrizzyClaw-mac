import Foundation

/// Chat message representation for local model server requests.
public struct LocalServerMessage: Codable, Sendable, Equatable {
    public var role: String
    public var content: String

    public init(role: String, content: String) {
        self.role = role
        self.content = content
    }
}

/// Delegate protocol for running inference on MLX models asynchronously (implemented in GrizzyClawMLX / UI).
public protocol MLXInferenceServing: Sendable {
    func generateCompletion(
        modelId: String,
        messages: [LocalServerMessage],
        temperature: Double,
        maxTokens: Int?,
        systemPrompt: String?,
        tools: [[String: Any]]?
    ) async throws -> String

    func streamCompletion(
        modelId: String,
        messages: [LocalServerMessage],
        temperature: Double,
        maxTokens: Int?,
        systemPrompt: String?,
        tools: [[String: Any]]?,
        onToken: @Sendable @escaping (String) -> Void
    ) async throws -> String

    func pullModel(
        modelId: String,
        onProgress: @Sendable @escaping (Double, String) -> Void
    ) async throws

    func deleteModel(
        modelId: String
    ) async throws -> Bool
}

/// Standalone MLX Model Server implementing OpenAI `/v1/*` and Ollama `/api/*` APIs (parity with Ollama & LM Studio).
public enum GrizzyClawMLXServerEngine {
    private static let lock = NSLock()
    private nonisolated(unsafe) static var _serverDelegate: (any MLXInferenceServing)?

    public static func setDelegate(_ delegate: (any MLXInferenceServing)?) {
        lock.lock()
        defer { lock.unlock() }
        _serverDelegate = delegate
    }

    public static func delegate() -> (any MLXInferenceServing)? {
        lock.lock()
        defer { lock.unlock() }
        return _serverDelegate
    }

    // MARK: - OpenAI Endpoints

    /// `GET /v1/models` and `GET /models`
    public static func handleListModels() -> ControlHTTPResponse {
        let models = LocalMLXModelCatalog.scanLocalModels()
        let items: [[String: Any]] = models.map { model in
            [
                "id": model.id,
                "object": "model",
                "created": Int(Date().timeIntervalSince1970),
                "owned_by": "grizzyclaw-mlx",
                "permission": [],
                "root": model.id,
                "parent": NSNull(),
                "details": [
                    "family": model.familyName,
                    "parameter_size": model.parameterCount ?? "unknown",
                    "quantization": model.quantization ?? "none",
                    "context_window": model.contextWindow ?? 131072,
                    "is_vlm": model.isVLM,
                    "is_downloaded": model.isDownloaded,
                    "compatibility": model.compatibility.rawValue,
                ],
            ]
        }
        let payload: [String: Any] = [
            "object": "list",
            "data": items,
        ]
        return .json(200, object: payload)
    }

    /// `GET /v1/models/{id}`
    public static func handleGetModel(id: String) -> ControlHTTPResponse {
        let models = LocalMLXModelCatalog.scanLocalModels()
        guard let model = models.first(where: { $0.id.caseInsensitiveCompare(id) == .orderedSame || $0.name.caseInsensitiveCompare(id) == .orderedSame }) else {
            return .json(404, object: ["error": ["message": "Model '\(id)' not found", "type": "invalid_request_error"]])
        }
        let payload: [String: Any] = [
            "id": model.id,
            "object": "model",
            "created": Int(Date().timeIntervalSince1970),
            "owned_by": "grizzyclaw-mlx",
            "permission": [],
            "root": model.id,
            "details": [
                "family": model.familyName,
                "parameter_size": model.parameterCount ?? "unknown",
                "quantization": model.quantization ?? "none",
                "context_window": model.contextWindow ?? 131072,
                "is_vlm": model.isVLM,
                "is_downloaded": model.isDownloaded,
                "compatibility": model.compatibility.rawValue,
            ],
        ]
        return .json(200, object: payload)
    }

    /// `POST /v1/chat/completions` (OpenAI synchronous completion)
    public static func handleChatCompletions(body: Data?) async -> ControlHTTPResponse {
        guard let body,
              let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any]
        else {
            return .json(400, object: ["error": ["message": "Invalid JSON body", "type": "invalid_request_error"]])
        }

        let modelId = (json["model"] as? String) ?? "mlx-community/Ornith-1.5-35B-A3B-8bit"
        let temperature = (json["temperature"] as? Double) ?? 0.7
        let maxTokens = (json["max_tokens"] as? Int) ?? (json["max_completion_tokens"] as? Int)
        let tools = json["tools"] as? [[String: Any]]

        guard let rawMessages = json["messages"] as? [[String: Any]] else {
            return .json(400, object: ["error": ["message": "Missing 'messages' array", "type": "invalid_request_error"]])
        }

        var systemPrompt: String?
        var messages: [LocalServerMessage] = []

        for item in rawMessages {
            let roleStr = (item["role"] as? String) ?? "user"
            let contentStr = (item["content"] as? String) ?? ""
            if roleStr == "system", systemPrompt == nil {
                systemPrompt = contentStr
            }
            messages.append(LocalServerMessage(role: roleStr, content: contentStr))
        }

        guard let runner = delegate() else {
            return .json(503, object: [
                "error": [
                    "message": "MLX inference runner not registered. Start GrizzyClaw app to enable local MLX engine.",
                    "type": "server_error",
                ],
            ])
        }

        do {
            let reply = try await runner.generateCompletion(
                modelId: modelId,
                messages: messages,
                temperature: temperature,
                maxTokens: maxTokens,
                systemPrompt: systemPrompt,
                tools: tools
            )
            let completionId = "chatcmpl-" + UUID().uuidString.prefix(12)
            let created = Int(Date().timeIntervalSince1970)
            let promptTokens = messages.map(\.content).joined().count / 4
            let completionTokens = reply.count / 4
            let payload: [String: Any] = [
                "id": completionId,
                "object": "chat.completion",
                "created": created,
                "model": modelId,
                "system_fingerprint": "fp_mlx_apple_silicon",
                "choices": [
                    [
                        "index": 0,
                        "message": [
                            "role": "assistant",
                            "content": reply,
                        ],
                        "finish_reason": "stop",
                    ],
                ],
                "usage": [
                    "prompt_tokens": promptTokens,
                    "completion_tokens": completionTokens,
                    "total_tokens": promptTokens + completionTokens,
                ],
            ]
            return .json(200, object: payload)
        } catch {
            return .json(500, object: [
                "error": [
                    "message": "MLX generation failed: \(error.localizedDescription)",
                    "type": "server_error",
                ],
            ])
        }
    }

    /// `POST /v1/completions` (OpenAI raw prompt completion)
    public static func handleTextCompletions(body: Data?) async -> ControlHTTPResponse {
        guard let body,
              let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any]
        else {
            return .json(400, object: ["error": ["message": "Invalid JSON body", "type": "invalid_request_error"]])
        }

        let modelId = (json["model"] as? String) ?? "mlx-community/Ornith-1.5-35B-A3B-8bit"
        let prompt = (json["prompt"] as? String) ?? ""
        let temperature = (json["temperature"] as? Double) ?? 0.7
        let maxTokens = (json["max_tokens"] as? Int) ?? 1024

        guard let runner = delegate() else {
            return .json(503, object: ["error": ["message": "MLX inference runner not registered", "type": "server_error"]])
        }

        do {
            let reply = try await runner.generateCompletion(
                modelId: modelId,
                messages: [LocalServerMessage(role: "user", content: prompt)],
                temperature: temperature,
                maxTokens: maxTokens,
                systemPrompt: nil,
                tools: nil
            )
            let completionId = "cmpl-" + UUID().uuidString.prefix(12)
            let created = Int(Date().timeIntervalSince1970)
            let payload: [String: Any] = [
                "id": completionId,
                "object": "text_completion",
                "created": created,
                "model": modelId,
                "choices": [
                    [
                        "text": reply,
                        "index": 0,
                        "logprobs": NSNull(),
                        "finish_reason": "stop",
                    ],
                ],
                "usage": [
                    "prompt_tokens": prompt.count / 4,
                    "completion_tokens": reply.count / 4,
                    "total_tokens": (prompt.count + reply.count) / 4,
                ],
            ]
            return .json(200, object: payload)
        } catch {
            return .json(500, object: ["error": ["message": error.localizedDescription, "type": "server_error"]])
        }
    }

    // MARK: - Ollama API Endpoints

    /// `GET /api/tags`
    public static func handleOllamaTags() -> ControlHTTPResponse {
        let models = LocalMLXModelCatalog.scanLocalModels()
        let isoFormatter = ISO8601DateFormatter()
        isoFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        let items: [[String: Any]] = models.map { model in
            let dateStr = isoFormatter.string(from: model.releasedAt ?? Date())
            return [
                "name": model.id,
                "model": model.id,
                "modified_at": dateStr,
                "size": model.sizeBytes ?? Int64(model.estimatedRAMGB * 1024 * 1024 * 1024 * 0.75),
                "digest": "sha256:" + String(abs(model.id.hashValue)),
                "details": [
                    "parent_model": "",
                    "format": "mlx",
                    "family": model.familyName.lowercased(),
                    "families": [model.familyName.lowercased()],
                    "parameter_size": model.parameterCount ?? "unknown",
                    "quantization_level": model.quantization ?? "unknown",
                ],
            ]
        }
        return .json(200, object: ["models": items])
    }

    /// `GET /api/version`
    public static func handleOllamaVersion() -> ControlHTTPResponse {
        return .json(200, object: ["version": "0.5.4", "runtime": "grizzyclaw-mlx", "device": "Apple Silicon"])
    }

    /// `POST /api/show`
    public static func handleOllamaShow(body: Data?) -> ControlHTTPResponse {
        guard let body,
              let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let name = json["name"] as? String
        else {
            return .json(400, object: ["error": "model name required"])
        }
        let models = LocalMLXModelCatalog.scanLocalModels()
        guard let model = models.first(where: { $0.id.caseInsensitiveCompare(name) == .orderedSame }) else {
            return .json(404, object: ["error": "model '\(name)' not found"])
        }
        let payload: [String: Any] = [
            "modelfile": "# MLX Model: \(model.name)\nFROM \(model.id)\nPARAMETER temperature 0.7",
            "parameters": "temperature 0.7\ncontext_window \(model.contextWindow ?? 131072)",
            "template": "{{ .System }}\n{{ .Prompt }}",
            "details": [
                "format": "mlx",
                "family": model.familyName.lowercased(),
                "parameter_size": model.parameterCount ?? "unknown",
                "quantization_level": model.quantization ?? "unknown",
            ],
            "model_info": [
                "general.architecture": model.modelType ?? "mlx",
                "general.name": model.name,
                "general.context_length": model.contextWindow ?? 131072,
            ],
        ]
        return .json(200, object: payload)
    }

    /// `POST /api/chat` (Ollama chat endpoint)
    public static func handleOllamaChat(body: Data?) async -> ControlHTTPResponse {
        guard let body,
              let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any]
        else {
            return .json(400, object: ["error": "Invalid JSON body"])
        }

        let modelId = (json["model"] as? String) ?? "mlx-community/Ornith-1.5-35B-A3B-8bit"
        guard let rawMessages = json["messages"] as? [[String: Any]] else {
            return .json(400, object: ["error": "Missing 'messages' array"])
        }

        var systemPrompt: String?
        var messages: [LocalServerMessage] = []

        for item in rawMessages {
            let roleStr = (item["role"] as? String) ?? "user"
            let contentStr = (item["content"] as? String) ?? ""
            if roleStr == "system", systemPrompt == nil {
                systemPrompt = contentStr
            }
            messages.append(LocalServerMessage(role: roleStr, content: contentStr))
        }

        var temperature = 0.7
        var maxTokens: Int?
        if let options = json["options"] as? [String: Any] {
            if let temp = options["temperature"] as? Double { temperature = temp }
            if let numPredict = options["num_predict"] as? Int { maxTokens = numPredict }
        }

        guard let runner = delegate() else {
            return .json(503, object: ["error": "MLX inference runner not registered"])
        }

        do {
            let reply = try await runner.generateCompletion(
                modelId: modelId,
                messages: messages,
                temperature: temperature,
                maxTokens: maxTokens,
                systemPrompt: systemPrompt,
                tools: nil
            )
            let isoFormatter = ISO8601DateFormatter()
            isoFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let payload: [String: Any] = [
                "model": modelId,
                "created_at": isoFormatter.string(from: Date()),
                "message": [
                    "role": "assistant",
                    "content": reply,
                ],
                "done": true,
                "total_duration": 500_000_000,
                "load_duration": 50_000_000,
                "prompt_eval_count": messages.map(\.content).joined().count / 4,
                "eval_count": reply.count / 4,
            ]
            return .json(200, object: payload)
        } catch {
            return .json(500, object: ["error": error.localizedDescription])
        }
    }

    /// `POST /api/generate` (Ollama text completion endpoint)
    public static func handleOllamaGenerate(body: Data?) async -> ControlHTTPResponse {
        guard let body,
              let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any]
        else {
            return .json(400, object: ["error": "Invalid JSON body"])
        }

        let modelId = (json["model"] as? String) ?? "mlx-community/Ornith-1.5-35B-A3B-8bit"
        let prompt = (json["prompt"] as? String) ?? ""
        let systemPrompt = json["system"] as? String

        var temperature = 0.7
        var maxTokens: Int?
        if let options = json["options"] as? [String: Any] {
            if let temp = options["temperature"] as? Double { temperature = temp }
            if let numPredict = options["num_predict"] as? Int { maxTokens = numPredict }
        }

        guard let runner = delegate() else {
            return .json(503, object: ["error": "MLX inference runner not registered"])
        }

        do {
            let reply = try await runner.generateCompletion(
                modelId: modelId,
                messages: [LocalServerMessage(role: "user", content: prompt)],
                temperature: temperature,
                maxTokens: maxTokens,
                systemPrompt: systemPrompt,
                tools: nil
            )
            let isoFormatter = ISO8601DateFormatter()
            isoFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let payload: [String: Any] = [
                "model": modelId,
                "created_at": isoFormatter.string(from: Date()),
                "response": reply,
                "done": true,
                "context": [1, 2, 3],
                "total_duration": 400_000_000,
                "load_duration": 40_000_000,
                "prompt_eval_count": prompt.count / 4,
                "eval_count": reply.count / 4,
            ]
            return .json(200, object: payload)
        } catch {
            return .json(500, object: ["error": error.localizedDescription])
        }
    }

    /// `POST /v1/models/pull` or `POST /api/pull`
    public static func handlePullModel(body: Data?) async -> ControlHTTPResponse {
        guard let body,
              let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let modelId = (json["model"] as? String) ?? (json["name"] as? String)
        else {
            return .json(400, object: ["error": "model or name required"])
        }
        guard let runner = delegate() else {
            return .json(503, object: ["error": "MLX download runner not registered"])
        }
        do {
            try await runner.pullModel(modelId: modelId) { _, _ in }
            return .json(200, object: ["status": "success", "message": "Model '\(modelId)' downloaded successfully."])
        } catch {
            return .json(500, object: ["error": "Failed to download '\(modelId)': \(error.localizedDescription)"])
        }
    }

    /// `DELETE /v1/models/{id}` or `DELETE /api/delete`
    public static func handleDeleteModel(modelId: String) async -> ControlHTTPResponse {
        guard let runner = delegate() else {
            return .json(503, object: ["error": "MLX delete runner not registered"])
        }
        do {
            let success = try await runner.deleteModel(modelId: modelId)
            if success {
                return .json(200, object: ["status": "success", "message": "Model '\(modelId)' removed."])
            } else {
                return .json(404, object: ["error": "Model '\(modelId)' not found on disk."])
            }
        } catch {
            return .json(500, object: ["error": error.localizedDescription])
        }
    }
}
