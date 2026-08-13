import Foundation

public struct ChatImageAttachment: Sendable, Codable, Equatable {
    public let filePath: String

    public init(filePath: String) {
        self.filePath = filePath
    }
}

public struct ChatMessage: Identifiable, Sendable, Equatable {
    public enum Role: String, Sendable {
        case system
        case user
        case assistant
        /// MCP / internal tool output injected after a TOOL_CALL (shown as “Tool”, not “You”).
        case tool
    }

    public let id: UUID
    public var role: Role
    public var content: String
    /// Local image files attached to a user turn (sent as multimodal content when the provider supports vision).
    public var imageAttachments: [ChatImageAttachment]
    /// Provider-native tool calls emitted in this assistant turn (OpenAI / Anthropic).
    public var nativeToolCalls: [NativeToolCallRecord]?
    /// When set on a `.tool` message, replays as provider-native tool_result / tool role.
    public var toolCallId: String?
    /// Token usage and cost telemetry for this message (populated by stream clients).
    public var telemetry: MessageTelemetry?
    /// Extended thinking / reasoning trace (LM Studio `reasoning.delta`, Anthropic thinking, OpenAI `reasoning_content`).
    public var reasoningContent: String?
    /// Downloadable / previewable artifacts extracted from this turn (code, html, A2UI, files).
    public var artifacts: [ChatArtifact]

    public init(
        id: UUID = UUID(),
        role: Role,
        content: String,
        imageAttachments: [ChatImageAttachment] = [],
        nativeToolCalls: [NativeToolCallRecord]? = nil,
        toolCallId: String? = nil,
        reasoningContent: String? = nil,
        artifacts: [ChatArtifact] = []
    ) {
        self.id = id
        self.role = role
        self.content = content
        self.imageAttachments = imageAttachments
        self.nativeToolCalls = nativeToolCalls
        self.toolCallId = toolCallId
        self.reasoningContent = reasoningContent
        self.artifacts = artifacts
    }

    public static func == (lhs: ChatMessage, rhs: ChatMessage) -> Bool {
        lhs.id == rhs.id
            && lhs.role == rhs.role
            && lhs.content == rhs.content
            && lhs.imageAttachments == rhs.imageAttachments
            && lhs.nativeToolCalls == rhs.nativeToolCalls
            && lhs.toolCallId == rhs.toolCallId
            && lhs.telemetry == rhs.telemetry
            && lhs.reasoningContent == rhs.reasoningContent
            && lhs.artifacts == rhs.artifacts
    }
}

/// A previewable / downloadable blob tied to a chat message.
public struct ChatArtifact: Sendable, Codable, Equatable, Identifiable {
    public enum Kind: String, Sendable, Codable {
        case code
        case markdown
        case html
        case a2ui
        case file
        case text
    }

    public var id: UUID
    public var kind: Kind
    public var title: String
    public var language: String?
    public var content: String
    public var filePath: String?

    public init(
        id: UUID = UUID(),
        kind: Kind,
        title: String,
        language: String? = nil,
        content: String,
        filePath: String? = nil
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.language = language
        self.content = content
        self.filePath = filePath
    }

    public var suggestedFileName: String {
        if let filePath, !filePath.isEmpty {
            return URL(fileURLWithPath: filePath).lastPathComponent
        }
        let base = title.isEmpty ? "artifact" : title
            .replacingOccurrences(of: " ", with: "-")
            .replacingOccurrences(of: "/", with: "-")
        switch kind {
        case .html: return base.hasSuffix(".html") ? base : "\(base).html"
        case .markdown: return base.hasSuffix(".md") ? base : "\(base).md"
        case .a2ui: return base.hasSuffix(".json") ? base : "\(base).a2ui.json"
        case .code:
            let ext = Self.extension(forLanguage: language)
            return base.contains(".") ? base : "\(base).\(ext)"
        case .file, .text:
            return base.contains(".") ? base : "\(base).txt"
        }
    }

    private static func `extension`(forLanguage language: String?) -> String {
        switch (language ?? "").lowercased() {
        case "swift": return "swift"
        case "python", "py": return "py"
        case "javascript", "js": return "js"
        case "typescript", "ts": return "ts"
        case "json": return "json"
        case "html": return "html"
        case "css": return "css"
        case "sql": return "sql"
        case "shell", "bash", "zsh", "sh": return "sh"
        default: return "txt"
        }
    }
}

/// Token usage and cost telemetry for a single chat message.
public struct MessageTelemetry: Sendable, Codable, Equatable {
    public let promptTokens: Int
    public let completionTokens: Int
    public let totalTokens: Int
    /// Estimated cost in USD (provider-dependent; nil if unknown).
    public let estimatedCostUSD: Double?

    public init(promptTokens: Int, completionTokens: Int, totalTokens: Int, estimatedCostUSD: Double? = nil) {
        self.promptTokens = promptTokens
        self.completionTokens = completionTokens
        self.totalTokens = totalTokens
        self.estimatedCostUSD = estimatedCostUSD
    }

    public static func == (lhs: MessageTelemetry, rhs: MessageTelemetry) -> Bool {
        lhs.promptTokens == rhs.promptTokens &&
        lhs.completionTokens == rhs.completionTokens &&
        lhs.totalTokens == rhs.totalTokens &&
        lhs.estimatedCostUSD == rhs.estimatedCostUSD
    }
}

// MARK: - Native tool calling (provider API)

public struct NativeToolCall: Sendable, Equatable {
    public let id: String
    public let name: String
    public let argumentsJSON: String

    public init(id: String, name: String, argumentsJSON: String) {
        self.id = id
        self.name = name
        self.argumentsJSON = argumentsJSON
    }

    public func parsedArguments() -> [String: Any] {
        guard let data = argumentsJSON.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return [:] }
        return obj
    }

    public func splitServerTool() -> (server: String, tool: String) {
        NativeToolNaming.split(name)
    }
}

public struct NativeToolCallRecord: Sendable, Codable, Equatable {
    public let id: String
    public let name: String
    public let argumentsJSON: String

    public init(id: String, name: String, argumentsJSON: String) {
        self.id = id
        self.name = name
        self.argumentsJSON = argumentsJSON
    }

    public init(from call: NativeToolCall) {
        self.init(id: call.id, name: call.name, argumentsJSON: call.argumentsJSON)
    }

    public func parsedArguments() -> [String: Any] {
        guard let data = argumentsJSON.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return [:] }
        return obj
    }
}

// MARK: - Multimodal payloads

public enum ChatMultimodalPayload {
    public static func openAIContent(text: String, imagePaths: [String]) -> Any {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let images = imagePaths.compactMap { dataURL(for: $0) }
        if images.isEmpty {
            return trimmed
        }
        var parts: [[String: Any]] = []
        if !trimmed.isEmpty {
            parts.append(["type": "text", "text": trimmed])
        }
        for url in images {
            parts.append([
                "type": "image_url",
                "image_url": ["url": url],
            ])
        }
        return parts.isEmpty ? trimmed : parts
    }

    public static func anthropicContent(text: String, imagePaths: [String]) -> Any {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let blocks = anthropicBlocks(text: trimmed, imagePaths: imagePaths)
        if blocks.count == 1, let only = blocks.first, only["type"] as? String == "text" {
            return only["text"] as? String ?? trimmed
        }
        return blocks
    }

    public static func anthropicBlocks(text: String, imagePaths: [String]) -> [[String: Any]] {
        var blocks: [[String: Any]] = []
        if !text.isEmpty {
            blocks.append(["type": "text", "text": text])
        }
        for path in imagePaths {
            guard let payload = anthropicImageBlock(for: path) else { continue }
            blocks.append(payload)
        }
        return blocks
    }

    /// LM Studio native `/api/v1/chat` `input`: string or `[message|image]` parts.
    public static func lmStudioV1Input(text: String, imagePaths: [String]) -> Any {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let images = imagePaths.compactMap { dataURL(for: $0) }
        if images.isEmpty {
            return trimmed
        }
        var parts: [[String: Any]] = []
        if !trimmed.isEmpty {
            parts.append(["type": "message", "content": trimmed])
        }
        for url in images {
            parts.append(["type": "image", "data_url": url])
        }
        return parts.isEmpty ? trimmed : parts
    }

    public static func anthropicImageBlock(for path: String) -> [String: Any]? {
        guard let data = fileData(for: path) else { return nil }
        let ext = (path as NSString).pathExtension.lowercased()
        let mediaType: String
        switch ext {
        case "png": mediaType = "image/png"
        case "jpg", "jpeg": mediaType = "image/jpeg"
        case "gif": mediaType = "image/gif"
        case "webp": mediaType = "image/webp"
        default: mediaType = "image/png"
        }
        return [
            "type": "image",
            "source": [
                "type": "base64",
                "media_type": mediaType,
                "data": data.base64EncodedString(),
            ],
        ]
    }

    public static func dataURL(for path: String) -> String? {
        guard let data = fileData(for: path) else { return nil }
        let ext = (path as NSString).pathExtension.lowercased()
        let mime: String
        switch ext {
        case "png": mime = "image/png"
        case "jpg", "jpeg": mime = "image/jpeg"
        case "gif": mime = "image/gif"
        case "webp": mime = "image/webp"
        default: mime = "application/octet-stream"
        }
        return "data:\(mime);base64,\(data.base64EncodedString())"
    }

    private static func fileData(for path: String) -> Data? {
        let expanded = (path as NSString).expandingTildeInPath
        guard FileManager.default.fileExists(atPath: expanded) else { return nil }
        return FileManager.default.contents(atPath: expanded)
    }
}
