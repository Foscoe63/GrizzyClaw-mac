import Foundation
import GrizzyClawCore

/// Amazon Bedrock Runtime `ConverseStream` (`application/vnd.amazon.eventstream`).
public enum BedrockConverseStreamClient {
    public static func stream(
        parameters: BedrockConverseParameters,
        conversation: [ChatMessage],
        usageInfoContainer: LLMStreamSessionBox.UsageInfoContainer,
        toolsContainer: LLMStreamSessionBox.ProviderToolsContainer? = nil,
        nativeToolCallsContainer: LLMStreamSessionBox.NativeToolCallsContainer? = nil
    ) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let box = LLMStreamSessionBox()
            let task = Task {
                await run(
                    parameters: parameters,
                    conversation: conversation,
                    sessionBox: box,
                    usageInfoContainer: usageInfoContainer,
                    toolsContainer: toolsContainer,
                    nativeToolCallsContainer: nativeToolCallsContainer,
                    continuation: continuation
                )
            }
            continuation.onTermination = { @Sendable _ in
                task.cancel()
            }
        }
    }

    private static func run(
        parameters: BedrockConverseParameters,
        conversation: [ChatMessage],
        sessionBox: LLMStreamSessionBox,
        usageInfoContainer: LLMStreamSessionBox.UsageInfoContainer,
        toolsContainer: LLMStreamSessionBox.ProviderToolsContainer?,
        nativeToolCallsContainer: LLMStreamSessionBox.NativeToolCallsContainer?,
        continuation: AsyncThrowingStream<String, Error>.Continuation
    ) async {
        defer { sessionBox.invalidate() }
        do {
            let body = BedrockConverseRequestBuilder.body(
                parameters: parameters,
                conversation: conversation,
                tools: toolsContainer?.tools
            )
            var request = URLRequest(url: parameters.converseStreamURL)
            request.httpMethod = "POST"
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("application/vnd.amazon.eventstream", forHTTPHeaderField: "Accept")
            if let key = parameters.apiKey, !key.isEmpty {
                request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            }
            if let sig = parameters.awsSigV4 {
                AWSSignatureV4.sign(request: &request, credentials: sig)
            }
            guard let session = sessionBox.urlSession() else {
                continuation.finish()
                return
            }
            let (bytes, response) = try await session.bytes(for: request)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                var errData = Data()
                for try await chunk in bytes {
                    errData.append(chunk)
                    if errData.count > 8_192 { break }
                }
                let text = String(data: errData, encoding: .utf8) ?? "HTTP \(http.statusCode)"
                throw URLError(.badServerResponse, userInfo: [NSLocalizedDescriptionKey: text])
            }
            let parser = AWSEventStream.Parser()
            var toolBuffers: [String: (name: String, input: String)] = [:]
            for try await chunk in bytes {
                parser.append(Data([chunk]))
                let messages = try parser.drain()
                for message in messages {
                    if message.messageType == "exception" {
                        let text = String(data: message.payload, encoding: .utf8) ?? "Bedrock exception"
                        throw URLError(.badServerResponse, userInfo: [NSLocalizedDescriptionKey: text])
                    }
                    guard let json = message.jsonObject else { continue }
                    if let usage = json["usage"] as? [String: Any] {
                        usageInfoContainer.info = [
                            "prompt_tokens": usage["inputTokens"] ?? 0,
                            "completion_tokens": usage["outputTokens"] ?? 0,
                            "total_tokens": usage["totalTokens"] ?? 0,
                        ]
                    }
                    if let delta = json["delta"] as? [String: Any] {
                        if let text = delta["text"] as? String, !text.isEmpty {
                            continuation.yield(text)
                        }
                        if let tool = delta["toolUse"] as? [String: Any] {
                            let id = (tool["toolUseId"] as? String) ?? UUID().uuidString
                            let name = (tool["name"] as? String) ?? toolBuffers[id]?.name ?? ""
                            let piece: String
                            if let input = tool["input"] as? String {
                                piece = input
                            } else if let obj = tool["input"] {
                                piece = (try? String(data: JSONSerialization.data(withJSONObject: obj), encoding: .utf8)) ?? ""
                            } else {
                                piece = ""
                            }
                            var buf = toolBuffers[id] ?? (name: name, input: "")
                            if !name.isEmpty { buf.name = name }
                            buf.input += piece
                            toolBuffers[id] = buf
                        }
                    }
                    if let start = json["start"] as? [String: Any],
                       let tool = start["toolUse"] as? [String: Any]
                    {
                        let id = (tool["toolUseId"] as? String) ?? UUID().uuidString
                        let name = (tool["name"] as? String) ?? ""
                        toolBuffers[id] = (name: name, input: toolBuffers[id]?.input ?? "")
                    }
                }
            }
            if !toolBuffers.isEmpty {
                nativeToolCallsContainer?.calls = toolBuffers.map { id, buf in
                    NativeToolCall(id: id, name: buf.name, argumentsJSON: buf.input.isEmpty ? "{}" : buf.input)
                }
            }
            continuation.finish()
        } catch {
            continuation.finish(throwing: error)
        }
    }
}

public enum BedrockConverseRequestBuilder {
    public static func converseStreamURL(region: String, modelId: String) -> URL? {
        let encoded = modelId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? modelId
        return URL(string: "https://bedrock-runtime.\(region).amazonaws.com/model/\(encoded)/converse-stream")
    }

    public static func body(
        parameters: BedrockConverseParameters,
        conversation: [ChatMessage],
        tools: [[String: Any]]?
    ) -> Data {
        var payload: [String: Any] = [
            "messages": converseMessages(conversation),
            "inferenceConfig": inferenceConfig(parameters),
        ]
        let system = parameters.systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if !system.isEmpty {
            payload["system"] = [["text": system]]
        }
        if let tools, !tools.isEmpty {
            payload["toolConfig"] = ["tools": bedrockTools(from: tools)]
        }
        return (try? JSONSerialization.data(withJSONObject: payload)) ?? Data("{}".utf8)
    }

    public static func converseMessages(_ conversation: [ChatMessage]) -> [[String: Any]] {
        var out: [[String: Any]] = []
        for message in conversation where message.role != .system {
            if message.role == .assistant, let calls = message.nativeToolCalls, !calls.isEmpty {
                var content: [[String: Any]] = []
                if !message.content.isEmpty {
                    content.append(["text": message.content])
                }
                for call in calls {
                    let input = (try? JSONSerialization.jsonObject(with: Data(call.argumentsJSON.utf8))) ?? [:]
                    content.append([
                        "toolUse": [
                            "toolUseId": call.id,
                            "name": call.name,
                            "input": input,
                        ] as [String: Any],
                    ])
                }
                out.append(["role": "assistant", "content": content])
                continue
            }
            if message.role == .tool, let callId = message.toolCallId {
                out.append([
                    "role": "user",
                    "content": [[
                        "toolResult": [
                            "toolUseId": callId,
                            "content": [["text": message.content]],
                        ] as [String: Any],
                    ]],
                ])
                continue
            }
            let role = message.role == .assistant ? "assistant" : "user"
            out.append(["role": role, "content": [["text": message.content]]])
        }
        return out
    }

    public static func bedrockTools(from openAITools: [[String: Any]]) -> [[String: Any]] {
        openAITools.compactMap { tool in
            let fn = (tool["function"] as? [String: Any]) ?? tool
            let name = (fn["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !name.isEmpty else { return nil }
            var spec: [String: Any] = ["name": name]
            if let desc = fn["description"] as? String { spec["description"] = desc }
            let schema = fn["parameters"] ?? ["type": "object", "properties": [:] as [String: Any]]
            spec["inputSchema"] = ["json": schema]
            return ["toolSpec": spec]
        }
    }

    private static func inferenceConfig(_ parameters: BedrockConverseParameters) -> [String: Any] {
        var cfg: [String: Any] = ["temperature": parameters.temperature]
        if let max = parameters.maxTokens, max > 0 {
            cfg["maxTokens"] = max
        }
        return cfg
    }
}
