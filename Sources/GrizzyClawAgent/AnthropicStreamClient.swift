import Foundation

/// Streams SSE from Anthropic Messages API (`POST /v1/messages`, `stream: true`), aligned with `grizzyclaw/llm/anthropic.py` text output.
public struct AnthropicStreamParameters: Sendable {
    public let providerId: String
    public let messagesURL: URL
    public let apiKey: String
    public let model: String
    public let temperature: Double
    public let maxTokens: Int
    public let systemPrompt: String
    /// When true, system text is sent as a cacheable Anthropic block (`cache_control: ephemeral`).
    public let promptCaching: Bool

    public init(
        providerId: String,
        messagesURL: URL,
        apiKey: String,
        model: String,
        temperature: Double,
        maxTokens: Int,
        systemPrompt: String,
        promptCaching: Bool = false
    ) {
        self.providerId = providerId
        self.messagesURL = messagesURL
        self.apiKey = apiKey
        self.model = model
        self.temperature = temperature
        self.maxTokens = maxTokens
        self.systemPrompt = systemPrompt
        self.promptCaching = promptCaching
    }
}

public enum AnthropicStreamClient {
    public static func stream(
        parameters: AnthropicStreamParameters,
        conversation: [ChatMessage],
        usageInfoContainer: LLMStreamSessionBox.UsageInfoContainer,
        toolsContainer: LLMStreamSessionBox.ProviderToolsContainer? = nil,
        nativeToolCallsContainer: LLMStreamSessionBox.NativeToolCallsContainer? = nil,
        reasoningContainer: LLMStreamSessionBox.ReasoningContainer? = nil
    ) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let box = LLMStreamSessionBox()
            let toolsBox = toolsContainer
            let nativeBox = nativeToolCallsContainer
            let reasoningBox = reasoningContainer
            let task = Task {
                await run(
                    parameters: parameters,
                    conversation: conversation,
                    sessionBox: box,
                    usageInfoContainer: usageInfoContainer,
                    toolsContainer: toolsBox,
                    nativeToolCallsContainer: nativeBox,
                    reasoningContainer: reasoningBox,
                    continuation: continuation
                )
            }
            continuation.onTermination = { @Sendable _ in
                task.cancel()
            }
        }
    }

    private static func run(
        parameters: AnthropicStreamParameters,
        conversation: [ChatMessage],
        sessionBox: LLMStreamSessionBox,
        usageInfoContainer: LLMStreamSessionBox.UsageInfoContainer,
        toolsContainer: LLMStreamSessionBox.ProviderToolsContainer?,
        nativeToolCallsContainer: LLMStreamSessionBox.NativeToolCallsContainer?,
        reasoningContainer: LLMStreamSessionBox.ReasoningContainer?,
        continuation: AsyncThrowingStream<String, Error>.Continuation
    ) async {
        defer { sessionBox.invalidate() }
        do {
            let (systemStr, anthropicMessages) = buildAnthropicPayload(
                systemPrompt: parameters.systemPrompt,
                conversation: conversation
            )
            guard !anthropicMessages.isEmpty else {
                continuation.finish(throwing: URLError(.cannotParseResponse))
                return
            }

            var payload: [String: Any] = [
                "model": parameters.model,
                "max_tokens": parameters.maxTokens,
                "messages": anthropicMessages,
                "temperature": parameters.temperature,
                "stream": true,
            ]
            if let s = systemStr, !s.isEmpty {
                if parameters.promptCaching {
                    payload["system"] = [[
                        "type": "text",
                        "text": s,
                        "cache_control": ["type": "ephemeral"],
                    ]]
                } else {
                    payload["system"] = s
                }
            }
            if let providerTools = toolsContainer?.tools, !providerTools.isEmpty {
                payload["tools"] = providerTools
            }
            if let thinking = anthropicThinkingPayload(model: parameters.model, maxTokens: parameters.maxTokens) {
                payload["thinking"] = thinking
                payload["temperature"] = 1
            }

            let body = try JSONSerialization.data(withJSONObject: payload, options: [])

            var req = URLRequest(url: parameters.messagesURL)
            req.httpMethod = "POST"
            req.httpBody = body
            req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
            req.setValue(parameters.apiKey, forHTTPHeaderField: "x-api-key")
            req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            if parameters.promptCaching {
                req.setValue("prompt-caching-2024-07-31", forHTTPHeaderField: "anthropic-beta")
            }

            guard let session = sessionBox.urlSession() else {
                continuation.finish()
                return
            }
            let (bytes, response) = try await session.bytes(for: req)
            guard let http = response as? HTTPURLResponse else {
                continuation.finish(throwing: URLError(.badServerResponse))
                return
            }
            guard (200...299).contains(http.statusCode) else {
                let errText = try await readErrorBody(bytes: bytes)
                continuation.finish(throwing: LLMStreamHTTPError.httpStatus(http.statusCode, errText))
                return
            }

            try await parseAnthropicSSE(
                bytes: bytes,
                usageInfoContainer: usageInfoContainer,
                nativeToolCallsContainer: nativeToolCallsContainer,
                reasoningContainer: reasoningContainer,
                continuation: continuation
            )
            continuation.finish()
        } catch is CancellationError {
            continuation.finish()
        } catch {
            continuation.finish(throwing: error)
        }
    }

    /// Mirrors `_convert_messages` in Python: merged system string + user/assistant only.
    private static func buildAnthropicPayload(
        systemPrompt: String,
        conversation: [ChatMessage]
    ) -> (system: String?, messages: [[String: Any]]) {
        var systemParts: [String] = []
        if !systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            systemParts.append(systemPrompt)
        }
        var out: [[String: Any]] = []
        for m in conversation {
            switch m.role {
            case .system:
                if !m.content.isEmpty {
                    systemParts.append(m.content)
                }
            case .user:
                if !m.imageAttachments.isEmpty {
                    let paths = m.imageAttachments.map(\.filePath)
                    out.append([
                        "role": "user",
                        "content": ChatMultimodalPayload.anthropicContent(text: m.content, imagePaths: paths),
                    ])
                } else {
                    out.append(["role": "user", "content": m.content])
                }
            case .tool:
                if let callId = m.toolCallId {
                    out.append([
                        "role": "user",
                        "content": [[
                            "type": "tool_result",
                            "tool_use_id": callId,
                            "content": m.content,
                        ]],
                    ])
                } else {
                    out.append(["role": "user", "content": m.content])
                }
            case .assistant:
                if let calls = m.nativeToolCalls, !calls.isEmpty {
                    var blocks: [[String: Any]] = []
                    if !m.content.isEmpty {
                        blocks.append(["type": "text", "text": m.content])
                    }
                    for call in calls {
                        var input: Any = [:] as [String: Any]
                        if let data = call.argumentsJSON.data(using: .utf8),
                           let parsed = try? JSONSerialization.jsonObject(with: data)
                        {
                            input = parsed
                        }
                        blocks.append([
                            "type": "tool_use",
                            "id": call.id,
                            "name": call.name,
                            "input": input,
                        ])
                    }
                    out.append(["role": "assistant", "content": blocks])
                } else {
                    out.append(["role": "assistant", "content": m.content])
                }
            }
        }
        let sys = systemParts.isEmpty ? nil : systemParts.joined(separator: "\n\n")
        return (sys, out)
    }

    private static func readErrorBody(bytes: URLSession.AsyncBytes) async throws -> String {
        var d = Data()
        for try await b in bytes {
            d.append(b)
            if d.count > 32_000 { break }
        }
        return String(data: d, encoding: .utf8) ?? ""
    }

    private static func anthropicThinkingPayload(model: String, maxTokens: Int) -> [String: Any]? {
        guard maxTokens >= 2048, modelSupportsExtendedThinking(model) else { return nil }
        let budget = min(max(1024, maxTokens / 4), maxTokens - 512)
        guard budget >= 1024 else { return nil }
        return ["type": "enabled", "budget_tokens": budget]
    }

    private static func modelSupportsExtendedThinking(_ model: String) -> Bool {
        let m = model.lowercased()
        return m.contains("3-7") || m.contains("3.7")
            || m.contains("sonnet-4") || m.contains("opus-4") || m.contains("haiku-4")
            || m.contains("claude-4")
    }

    private static func parseAnthropicSSE(
        bytes: URLSession.AsyncBytes,
        usageInfoContainer: LLMStreamSessionBox.UsageInfoContainer,
        nativeToolCallsContainer: LLMStreamSessionBox.NativeToolCallsContainer?,
        reasoningContainer: LLMStreamSessionBox.ReasoningContainer?,
        continuation: AsyncThrowingStream<String, Error>.Continuation
    ) async throws {
        var buffer = Data()
        var inputTokens = 0
        var outputTokens = 0
        var currentToolUse: (id: String, name: String, inputJSON: String)?
        let nl = Data("\n".utf8)
        for try await byte in bytes {
            try Task.checkCancellation()
            buffer.append(byte)
            while let range = buffer.range(of: nl) {
                var lineData = buffer.subdata(in: buffer.startIndex..<range.lowerBound)
                buffer.removeSubrange(..<range.upperBound)
                if lineData.last == 0x0D {
                    lineData.removeLast()
                }
                guard let line = String(data: lineData, encoding: .utf8) else { continue }
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                guard trimmed.hasPrefix("data: ") else { continue }
                let rest = String(trimmed.dropFirst(6))
                if rest == "[DONE]" {
                    flushAnthropicToolUse(currentToolUse, into: nativeToolCallsContainer)
                    return
                }
                guard let data = rest.data(using: .utf8),
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
                else {
                    continue
                }
                if let err = obj["error"] as? [String: Any],
                   let msg = err["message"] as? String {
                    throw LLMStreamHTTPError.httpStatus(400, msg)
                }
                guard let type = obj["type"] as? String else { continue }
                if type == "message_start",
                   let message = obj["message"] as? [String: Any],
                   let usage = message["usage"] as? [String: Any],
                   let inTok = usage["input_tokens"] as? Int {
                    inputTokens = inTok
                }
                if type == "message_delta",
                   let usage = obj["usage"] as? [String: Any],
                   let outTok = usage["output_tokens"] as? Int {
                    outputTokens = outTok
                    let merged: [String: Any] = [
                        "prompt_tokens": inputTokens,
                        "completion_tokens": outputTokens,
                        "total_tokens": inputTokens + outputTokens,
                    ]
                    usageInfoContainer.info = merged
                }
                if type == "content_block_start",
                   let block = obj["content_block"] as? [String: Any],
                   block["type"] as? String == "tool_use",
                   let id = block["id"] as? String,
                   let name = block["name"] as? String
                {
                    flushAnthropicToolUse(currentToolUse, into: nativeToolCallsContainer)
                    currentToolUse = (id: id, name: name, inputJSON: "")
                }
                if type == "content_block_delta",
                   let delta = obj["delta"] as? [String: Any],
                   delta["type"] as? String == "input_json_delta",
                   let partial = delta["partial_json"] as? String,
                   currentToolUse != nil
                {
                    currentToolUse?.inputJSON += partial
                }
                if type == "content_block_stop" {
                    flushAnthropicToolUse(currentToolUse, into: nativeToolCallsContainer)
                    currentToolUse = nil
                }
                if type == "content_block_delta" {
                    if let delta = obj["delta"] as? [String: Any],
                       let dType = delta["type"] as? String
                    {
                        if dType == "thinking_delta" {
                            let chunk = (delta["thinking"] as? String) ?? (delta["text"] as? String) ?? ""
                            if !chunk.isEmpty { reasoningContainer?.append(chunk) }
                        } else if dType == "text_delta",
                                  let text = delta["text"] as? String,
                                  !text.isEmpty
                        {
                            continuation.yield(text)
                        }
                    }
                }
            }
        }
        flushAnthropicToolUse(currentToolUse, into: nativeToolCallsContainer)
    }

    private static func flushAnthropicToolUse(
        _ current: (id: String, name: String, inputJSON: String)?,
        into container: LLMStreamSessionBox.NativeToolCallsContainer?
    ) {
        guard let container, let current else { return }
        container.calls.append(
            NativeToolCall(id: current.id, name: current.name, argumentsJSON: current.inputJSON)
        )
    }
}
