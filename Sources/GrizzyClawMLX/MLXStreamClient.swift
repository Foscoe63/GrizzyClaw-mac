import Foundation
import MLXLMCommon
import MLXLLM
import GrizzyClawAgent
import GrizzyClawCore

/// Streams text from a local MLX model (Hugging Face id) using mlx-swift-lm 3.x. Apple silicon only at resolve time; this type assumes the caller selected the `mlx` provider.
public enum MLXStreamClient {
    public static func stream(
        parameters: MLXStreamParameters,
        conversation: [ChatMessage],
        tools: [[String: Any]]? = nil,
        nativeToolCallsContainer: LLMStreamSessionBox.NativeToolCallsContainer? = nil,
        onLoadStatus: (@Sendable (String) -> Void)? = nil
    ) -> AsyncThrowingStream<String, Error> {
        let mlxTools = mlxToolSpecs(from: tools)
        return AsyncThrowingStream { continuation in
            let toolBox = nativeToolCallsContainer
            let task = Task {
                await run(
                    parameters: parameters,
                    conversation: conversation,
                    mlxTools: mlxTools,
                    nativeToolCallsContainer: toolBox,
                    onLoadStatus: onLoadStatus,
                    continuation: continuation
                )
            }
            continuation.onTermination = { @Sendable _ in
                task.cancel()
            }
        }
    }

    private static func run(
        parameters: MLXStreamParameters,
        conversation: [ChatMessage],
        mlxTools: [ToolSpec]?,
        nativeToolCallsContainer: LLMStreamSessionBox.NativeToolCallsContainer?,
        onLoadStatus: (@Sendable (String) -> Void)?,
        continuation: AsyncThrowingStream<String, Error>.Continuation
    ) async {
        do {
            let t0 = ContinuousClock.now
            func ms(_ since: ContinuousClock.Instant) -> Int {
                let d = ContinuousClock.now - since
                return Int(d.components.seconds * 1000 + d.components.attoseconds / 1_000_000_000_000_000)
            }
            onLoadStatus?("Loading MLX model…")
            let container = try await MLXModelCache.shared.container(
                downloadBase: parameters.downloadBaseDirectory,
                modelId: parameters.modelId,
                revision: parameters.revision,
                progressHandler: { progress in
                    let pct = Int((progress.fractionCompleted * 100).rounded())
                    if progress.fractionCompleted > 0, progress.fractionCompleted < 1 {
                        onLoadStatus?("Downloading MLX model… \(pct)%")
                    } else {
                        onLoadStatus?("Loading MLX weights…")
                    }
                }
            )
            GrizzyClawLog.info("MLX timing: model container ready in \(ms(t0)) ms (cached loads ≈ 0)")
            onLoadStatus?("Processing prompt…")

            let useNativeTools = !(mlxTools?.isEmpty ?? true)

            // Tokenizer chat templates (Jinja) usually only define user/assistant/system — not `tool`.
            // Native tool-capable models can take `.tool` turns; otherwise fold tool output into user.
            let prepared: [ChatMessage]
            if useNativeTools {
                prepared = conversation
            } else {
                prepared = Self.mergeToolMessagesIntoFollowingUser(conversation)
            }
            var mlxMessages = prepared.map { Self.toMLXMessage($0, nativeTools: useNativeTools) }
            if !mlxMessages.contains(where: { $0.role == Chat.Message.Role.user }) {
                let fallback = prepared.last(where: { $0.role == .user })?.content
                    ?? prepared.last?.content
                    ?? "Continue."
                let insertAt = mlxMessages.firstIndex(where: { $0.role != Chat.Message.Role.system }) ?? mlxMessages.count
                mlxMessages.insert(
                    Chat.Message(role: .user, content: sanitizeForHFChatTemplate(fallback)),
                    at: insertAt
                )
            }
            guard let last = mlxMessages.last else {
                continuation.finish(throwing: MLXStreamError.emptyConversation)
                return
            }

            let history = Array(mlxMessages.dropLast())
            let instructions = Self.sanitizeForHFChatTemplate(parameters.systemPrompt)
            // Use a reasonable default when maxOutputTokens is nil to avoid runaway generation.
            let effectiveMaxTokens = parameters.maxOutputTokens ?? 2048
            let generateParameters = GenerateParameters(
                maxTokens: effectiveMaxTokens,
                temperature: Float(parameters.temperature)
            )
            let sessionKey = "\(parameters.modelId)@\(parameters.revision)"
            func entry(_ m: ChatMessage) -> MLXSessionStore.Entry {
                .init(
                    role: m.role.rawValue,
                    text: sanitizeForHFChatTemplate(m.content),
                    calls: (m.nativeToolCalls ?? []).map(\.name))
            }
            // Only comparable when the MLX message list maps 1:1 onto the app's messages.
            let fullEntries: [MLXSessionStore.Entry]? =
                mlxMessages.count == prepared.count ? prepared.map(entry) : nil
            let session: ChatSession
            var pending: [Chat.Message] = [last]
            if let full = fullEntries,
               let continued = await MLXSessionStore.shared.continuation(key: sessionKey, full: full)
            {
                // Same conversation as last turn: continue its KV cache; only the new messages are prefilled.
                continued.handle.session.instructions = instructions
                continued.handle.session.tools = mlxTools
                continued.handle.session.generateParameters = generateParameters
                session = continued.handle.session
                pending = Array(mlxMessages[continued.consumed...])
                GrizzyClawLog.info("MLX timing: continuing cached session (+\(pending.count) new messages)")
            } else {
                session = ChatSession(
                    container,
                    instructions: instructions,
                    history: history,
                    generateParameters: generateParameters,
                    tools: mlxTools
                )
            }
            var emittedFirstToken = false
            var emittedText = ""
            var callNames: [String] = []
            let tPrompt = ContinuousClock.now
            var tokenChunks = 0
            let promptChars = instructions.count + mlxMessages.reduce(0) { $0 + $1.content.count }
            GrizzyClawLog.info("MLX timing: prompt ≈ \(promptChars) chars, \(mlxTools?.count ?? 0) tools, \(history.count) history msgs")
            defer {
                GrizzyClawLog.info("MLX timing: generation finished, \(tokenChunks) chunks, total since request \(ms(t0)) ms, since prompt start \(ms(tPrompt)) ms")
            }
            if useNativeTools {
                let stream = session.streamDetails(to: pending)
                for try await generation in stream {
                    if Task.isCancelled { break }
                    switch generation {
                    case .chunk(let piece):
                        if !piece.isEmpty {
                            if !emittedFirstToken {
                                emittedFirstToken = true
                                GrizzyClawLog.info("MLX timing: first token \(ms(tPrompt)) ms after prompt start (prefill)")
                                onLoadStatus?("Generating…")
                            }
                            tokenChunks += 1
                            emittedText += piece
                            if case .terminated = continuation.yield(piece) { break }
                        }
                    case .toolCall(let call):
                        callNames.append(call.function.name)
                        nativeToolCallsContainer?.calls.append(nativeCall(from: call))
                    case .info(let info):
                        GrizzyClawLog.info("MLX timing: prompt tokens prefilled \(info.promptTokenCount), served from cache \(info.cachedPromptTokenCount), generated \(info.generationTokenCount)")
                    case .reasoning, .rejectedToolCall, .steering:
                        // Reasoning is delivered separately from the answer (mlx-swift-lm 3.32+); steering and
                        // rejected tool calls are not part of the visible reply.
                        break
                    }
                }
            } else {
                let stream = session.streamResponse(to: pending)
                for try await piece in stream {
                    if Task.isCancelled { break }
                    if !emittedFirstToken, !piece.isEmpty {
                        emittedFirstToken = true
                        GrizzyClawLog.info("MLX timing: first token \(ms(tPrompt)) ms after prompt start (prefill)")
                        onLoadStatus?("Generating…")
                    }
                    if !piece.isEmpty { tokenChunks += 1; emittedText += piece }
                    if case .terminated = continuation.yield(piece) { break }
                }
            }
            if Task.isCancelled || fullEntries == nil {
                await MLXSessionStore.shared.forget(key: sessionKey)
            } else {
                let transcript = (fullEntries ?? [])
                    + [.init(role: "assistant", text: emittedText, calls: callNames)]
                await MLXSessionStore.shared.remember(
                    key: sessionKey, session: .init(session: session), transcript: transcript)
            }
            continuation.finish()
        } catch {
            if Task.isCancelled || error is CancellationError {
                continuation.finish()
            } else {
                continuation.finish(throwing: wrapChatTemplateError(error))
            }
        }
    }

    /// HF chat templates are Jinja. Message bodies (especially MCP tool results) may contain `{{` / `{%`, which the template engine can parse as directives and throw ``TemplateException``.
    static func sanitizeForHFChatTemplate(_ text: String) -> String {
        var s = text
        s = s.replacingOccurrences(of: "{{", with: "{ {")
        s = s.replacingOccurrences(of: "{%", with: "{ %")
        return s
    }

    /// Fold MCP tool transcripts into the next user message so Jinja chat templates never see `role: tool` (avoids ``TemplateException``).
    static func mergeToolMessagesIntoFollowingUser(_ messages: [ChatMessage]) -> [ChatMessage] {
        guard !messages.isEmpty else { return messages }
        var out: [ChatMessage] = []
        var i = messages.startIndex
        while i < messages.endIndex {
            let m = messages[i]
            if m.role != .tool {
                out.append(m)
                i = messages.index(after: i)
                continue
            }
            var combined = ""
            while i < messages.endIndex, messages[i].role == .tool {
                if !combined.isEmpty { combined += "\n\n" }
                combined += messages[i].content
                i = messages.index(after: i)
            }
            guard i < messages.endIndex, messages[i].role == .user else {
                out.append(ChatMessage(role: .user, content: "[Tool output]\n" + combined))
                continue
            }
            let u = messages[i]
            out.append(ChatMessage(role: .user, content: combined + "\n\n" + u.content))
            i = messages.index(after: i)
        }
        return out
    }

    /// Maps Jinja `TemplateException` (no LocalizedError) to a readable stream error.
    private static func wrapChatTemplateError(_ error: Error) -> Error {
        let typeName = String(describing: type(of: error))
        guard typeName.contains("TemplateException") else { return error }
        var detail: String?
        for child in Mirror(reflecting: error).children {
            if child.label == "message", let text = child.value as? String {
                detail = text
                break
            }
            if child.label == "message", let text = child.value as? String? {
                detail = text
                break
            }
        }
        return MLXStreamError.chatTemplate(detail)
    }

    static func mlxToolSpecs(from openAITools: [[String: Any]]?) -> [ToolSpec]? {
        guard let openAITools, !openAITools.isEmpty else { return nil }
        let specs = openAITools.compactMap { sendableDictionary($0) }
        return specs.isEmpty ? nil : specs
    }

    private static func toMLXMessage(_ m: ChatMessage, nativeTools: Bool) -> Chat.Message {
        let images = m.imageAttachments.compactMap { attachment -> UserInput.Image? in
            let expanded = (attachment.filePath as NSString).expandingTildeInPath
            guard FileManager.default.fileExists(atPath: expanded) else { return nil }
            return .url(URL(fileURLWithPath: expanded))
        }
        let text = sanitizeForHFChatTemplate(m.content)
        switch m.role {
        case .user:
            return Chat.Message(role: .user, content: text, images: images)
        case .assistant:
            if nativeTools, let records = m.nativeToolCalls, !records.isEmpty {
                let calls = records.map { record -> ToolCall in
                    var sendableArgs: [String: any Sendable] = [:]
                    for (k, v) in record.parsedArguments() {
                        if let s = sendableJSON(v) { sendableArgs[k] = s }
                    }
                    return ToolCall(
                        function: .init(name: record.name, arguments: sendableArgs),
                        id: record.id
                    )
                }
                return Chat.Message.assistant(text, images: images, toolCalls: calls)
            }
            return Chat.Message(role: .assistant, content: text)
        case .system:
            return Chat.Message(role: .system, content: text)
        case .tool:
            if nativeTools {
                return Chat.Message.tool(text, id: m.toolCallId)
            }
            return Chat.Message(role: .user, content: sanitizeForHFChatTemplate("[Tool output]\n" + m.content))
        }
    }

    private static func nativeCall(from call: ToolCall) -> NativeToolCall {
        let jsonObject = call.function.arguments.mapValues { $0.anyValue }
        let argsJSON: String
        if JSONSerialization.isValidJSONObject(jsonObject),
           let data = try? JSONSerialization.data(withJSONObject: jsonObject),
           let s = String(data: data, encoding: .utf8)
        {
            argsJSON = s
        } else {
            argsJSON = "{}"
        }
        return NativeToolCall(
            id: call.id ?? UUID().uuidString,
            name: call.function.name,
            argumentsJSON: argsJSON
        )
    }

    private static func sendableDictionary(_ dict: [String: Any]) -> ToolSpec? {
        var out: ToolSpec = [:]
        for (key, value) in dict {
            if let sendable = sendableJSON(value) {
                out[key] = sendable
            }
        }
        return out.isEmpty ? nil : out
    }

    private static func sendableJSON(_ value: Any) -> (any Sendable)? {
        switch value {
        case is NSNull:
            return nil
        case let s as String:
            return s
        case let b as Bool:
            return b
        case let i as Int:
            return i
        case let d as Double:
            return d
        case let n as NSNumber:
            if CFGetTypeID(n) == CFBooleanGetTypeID() {
                return n.boolValue
            }
            if CFNumberIsFloatType(n) {
                return n.doubleValue
            }
            return n.intValue
        case let arr as [Any]:
            return arr.compactMap { sendableJSON($0) }
        case let dict as [String: Any]:
            var out: [String: any Sendable] = [:]
            for (k, v) in dict {
                if let s = sendableJSON(v) { out[k] = s }
            }
            return out
        default:
            return String(describing: value)
        }
    }
}

private enum MLXStreamError: LocalizedError {
    case emptyConversation
    case chatTemplate(String?)

    var errorDescription: String? {
        switch self {
        case .emptyConversation:
            return "MLX: empty conversation."
        case .chatTemplate(let detail):
            if let detail, !detail.isEmpty {
                return "MLX chat template failed: \(detail)"
            }
            return "MLX chat template failed (Jinja.TemplateException)."
        }
    }
}
