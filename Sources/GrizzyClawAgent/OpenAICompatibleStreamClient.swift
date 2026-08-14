import Foundation
import GrizzyClawCore

/// Streams SSE from an OpenAI-compatible `POST .../chat/completions` endpoint (matches `grizzyclaw/llm/openai.py` delta extraction).
public enum OpenAICompatibleStreamClient {
    public static func stream(
        parameters: ResolvedChatParameters,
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
        parameters: ResolvedChatParameters,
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
            var apiMessages: [[String: Any]] = [
                ["role": "system", "content": parameters.systemPrompt],
            ]
            for m in conversation where m.role != .system {
                if m.role == .assistant, let calls = m.nativeToolCalls, !calls.isEmpty {
                    let msg: [String: Any] = [
                        "role": "assistant",
                        "content": m.content.isEmpty ? NSNull() : m.content,
                        "tool_calls": calls.map { record in
                            [
                                "id": record.id,
                                "type": "function",
                                "function": [
                                    "name": record.name,
                                    "arguments": record.argumentsJSON,
                                ],
                            ] as [String: Any]
                        },
                    ]
                    apiMessages.append(msg)
                    continue
                }
                if m.role == .tool, let callId = m.toolCallId {
                    apiMessages.append([
                        "role": "tool",
                        "tool_call_id": callId,
                        "content": m.content,
                    ])
                    continue
                }
                // Legacy: fold tool-round results as user when no native id.
                let apiRole = m.role == .tool ? "user" : m.role.rawValue
                if m.role == .user, !m.imageAttachments.isEmpty {
                    let paths = m.imageAttachments.map(\.filePath)
                    apiMessages.append([
                        "role": apiRole,
                        "content": ChatMultimodalPayload.openAIContent(text: m.content, imagePaths: paths),
                    ])
                } else {
                    apiMessages.append(["role": apiRole, "content": m.content])
                }
            }

            guard let session = sessionBox.urlSession() else {
                continuation.finish()
                return
            }

            let providerTools = toolsContainer?.tools
            let includeTools = shouldSendTools(
                url: parameters.chatCompletionsURL,
                providerTools: providerTools
            )
            var (bytes, response) = try await postChatCompletions(
                parameters: parameters,
                messages: apiMessages,
                includeTools: includeTools,
                providerTools: providerTools,
                session: session
            )
            guard let http = response as? HTTPURLResponse else {
                continuation.finish(throwing: URLError(.badServerResponse))
                return
            }
            if !(200...299).contains(http.statusCode) {
                let errText = try await readErrorBody(bytes: bytes)
                if includeTools, http.statusCode == 400, LLMStreamUnrecognizedKeys.rejectsTools(errText) {
                    OpenAICompatToolCapability.shared.markToolsUnsupported(on: parameters.chatCompletionsURL)
                    (bytes, response) = try await postChatCompletions(
                        parameters: parameters,
                        messages: apiMessages,
                        includeTools: false,
                        providerTools: providerTools,
                        session: session
                    )
                    guard let retryHTTP = response as? HTTPURLResponse else {
                        continuation.finish(throwing: URLError(.badServerResponse))
                        return
                    }
                    guard (200...299).contains(retryHTTP.statusCode) else {
                        let retryText = try await readErrorBody(bytes: bytes)
                        continuation.finish(throwing: LLMStreamHTTPError.httpStatus(retryHTTP.statusCode, retryText))
                        return
                    }
                } else {
                    continuation.finish(throwing: LLMStreamHTTPError.httpStatus(http.statusCode, errText))
                    return
                }
            }

            try await parseSSE(
                bytes: bytes,
                sessionBox: sessionBox,
                usageInfoContainer: usageInfoContainer,
                nativeToolCallsContainer: nativeToolCallsContainer,
                reasoningContainer: reasoningContainer,
                continuation: continuation
            )
            continuation.yield("\n")
            continuation.finish()
        } catch is CancellationError {
            continuation.finish()
        } catch {
            continuation.finish(throwing: error)
        }
    }

    static func shouldSendTools(url: URL, providerTools: [[String: Any]]?) -> Bool {
        guard let providerTools, !providerTools.isEmpty else { return false }
        return OpenAICompatToolCapability.shared.allowsTools(on: url)
    }

    /// Builds the OpenAI chat-completions JSON body. `includeTools` is false for servers that 400 on `tools`.
    static func chatCompletionsPayload(
        parameters: ResolvedChatParameters,
        messages: [[String: Any]],
        includeTools: Bool,
        providerTools: [[String: Any]]?
    ) -> [String: Any] {
        var payload: [String: Any] = [
            "model": parameters.model,
            "messages": messages,
            "temperature": parameters.temperature,
            "stream": true,
        ]
        if includeTools, let providerTools, !providerTools.isEmpty {
            payload["tools"] = providerTools
            payload["tool_choice"] = "auto"
        }
        if let m = parameters.maxTokens {
            payload["max_tokens"] = m
        }
        if let fp = parameters.frequencyPenalty {
            payload["frequency_penalty"] = fp
        }
        return payload
    }

    private static func postChatCompletions(
        parameters: ResolvedChatParameters,
        messages: [[String: Any]],
        includeTools: Bool,
        providerTools: [[String: Any]]?,
        session: URLSession
    ) async throws -> (URLSession.AsyncBytes, URLResponse) {
        let payload = chatCompletionsPayload(
            parameters: parameters,
            messages: messages,
            includeTools: includeTools,
            providerTools: providerTools
        )
        let body = try JSONSerialization.data(withJSONObject: payload, options: [])
        var req = URLRequest(url: parameters.chatCompletionsURL)
        req.httpMethod = "POST"
        req.httpBody = body
        req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        for (header, value) in parameters.extraHeaders where !header.isEmpty {
            req.setValue(value, forHTTPHeaderField: header)
        }
        if let k = parameters.apiKey, !k.isEmpty {
            req.setValue("Bearer \(k)", forHTTPHeaderField: "Authorization")
        }
        if let sig = parameters.awsSigV4 {
            AWSSignatureV4.sign(request: &req, credentials: sig)
        }
        return try await session.bytes(for: req)
    }

    private static func readErrorBody(bytes: URLSession.AsyncBytes) async throws -> String {
        var d = Data()
        for try await b in bytes {
            d.append(b)
            if d.count > 32_000 { break }
        }
        return String(data: d, encoding: .utf8) ?? ""
    }

    private static func parseSSE(
        bytes: URLSession.AsyncBytes,
        sessionBox: LLMStreamSessionBox,
        usageInfoContainer: LLMStreamSessionBox.UsageInfoContainer,
        nativeToolCallsContainer: LLMStreamSessionBox.NativeToolCallsContainer?,
        reasoningContainer: LLMStreamSessionBox.ReasoningContainer?,
        continuation: AsyncThrowingStream<String, Error>.Continuation
    ) async throws {
        var buffer = Data()
        var partialToolCalls: [Int: (id: String?, name: String?, args: String)] = [:]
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
                let rest: String
                if trimmed.hasPrefix("data: ") {
                    rest = String(trimmed.dropFirst(6))
                } else if trimmed.hasPrefix("data:") {
                    rest = String(trimmed.dropFirst(5)).trimmingCharacters(in: .whitespaces)
                } else {
                    continue
                }
                if rest == "[DONE]" {
                    flushNativeToolCalls(partialToolCalls, into: nativeToolCallsContainer)
                    return
                }
                if let data = rest.data(using: .utf8),
                   let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
                {
                    if let usage = obj["usage"] as? [String: Any] {
                        sessionBox.usageInfo = usage
                        usageInfoContainer.info = usage
                    }
                    accumulateOpenAIToolCalls(from: obj, partial: &partialToolCalls)
                    accumulateOpenAIReasoning(from: obj, into: reasoningContainer)
                }
                guard let data = rest.data(using: .utf8),
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let piece = extractStreamText(from: obj),
                      !piece.isEmpty
                else {
                    continue
                }
                continuation.yield(piece)
            }
        }
        flushNativeToolCalls(partialToolCalls, into: nativeToolCallsContainer)
    }

    private static func accumulateOpenAIReasoning(
        from data: [String: Any],
        into container: LLMStreamSessionBox.ReasoningContainer?
    ) {
        guard let container else { return }
        guard let choices = data["choices"] as? [[String: Any]], let first = choices.first else { return }
        if let delta = first["delta"] as? [String: Any] {
            if let s = delta["reasoning_content"] as? String, !s.isEmpty {
                container.append(s)
            } else if let s = delta["reasoning"] as? String, !s.isEmpty {
                container.append(s)
            }
        }
        if let msg = first["message"] as? [String: Any] {
            if let s = msg["reasoning_content"] as? String, !s.isEmpty {
                container.append(s)
            } else if let s = msg["reasoning"] as? String, !s.isEmpty {
                container.append(s)
            }
        }
    }

    private static func accumulateOpenAIToolCalls(
        from data: [String: Any],
        partial: inout [Int: (id: String?, name: String?, args: String)]
    ) {
        guard let choices = data["choices"] as? [[String: Any]], let first = choices.first,
              let delta = first["delta"] as? [String: Any],
              let toolCalls = delta["tool_calls"] as? [[String: Any]]
        else { return }

        for tc in toolCalls {
            let index = tc["index"] as? Int ?? 0
            var entry = partial[index] ?? (id: nil, name: nil, args: "")
            if let id = tc["id"] as? String { entry.id = id }
            if let fn = tc["function"] as? [String: Any] {
                if let name = fn["name"] as? String { entry.name = name }
                if let args = fn["arguments"] as? String { entry.args += args }
            }
            partial[index] = entry
        }
    }

    private static func flushNativeToolCalls(
        _ partial: [Int: (id: String?, name: String?, args: String)],
        into container: LLMStreamSessionBox.NativeToolCallsContainer?
    ) {
        guard let container else { return }
        let ordered = partial.keys.sorted().compactMap { partial[$0] }
        for entry in ordered {
            guard let id = entry.id, let name = entry.name else { continue }
            container.calls.append(NativeToolCall(id: id, name: name, argumentsJSON: entry.args))
        }
    }

    /// Aggregates assistant text from OpenAI-style streaming chunks (LM Studio, OpenAI, proxies).
    private static func extractStreamText(from data: [String: Any]) -> String? {
        guard let choices = data["choices"] as? [[String: Any]], let first = choices.first else { return nil }

        if let msg = first["message"] as? [String: Any] {
            if let s = stringFromContentValue(msg["content"]), !s.isEmpty { return s }
        }

        if let delta = first["delta"] as? [String: Any] {
            var parts: [String] = []
            if let s = stringFromContentValue(delta["content"]), !s.isEmpty { parts.append(s) }
            if let s = delta["refusal"] as? String, !s.isEmpty { parts.append(s) }
            if let s = delta["text"] as? String, !s.isEmpty { parts.append(s) }
            if !parts.isEmpty { return parts.joined() }
        }

        if let text = first["text"] as? String, !text.isEmpty {
            return text
        }
        return nil
    }

    /// `content` may be a string or a list of structured parts (multimodal / newer APIs).
    private static func stringFromContentValue(_ value: Any?) -> String? {
        guard let value else { return nil }
        if let s = value as? String { return s.isEmpty ? nil : s }
        guard let arr = value as? [[String: Any]] else { return nil }
        var acc = ""
        for item in arr {
            if let t = item["text"] as? String { acc += t }
            else if let t = item["content"] as? String { acc += t }
        }
        return acc.isEmpty ? nil : acc
    }
}
