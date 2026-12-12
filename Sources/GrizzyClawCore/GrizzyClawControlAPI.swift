import Foundation

public struct ControlHTTPRequest: Sendable {
    public var method: String
    public var path: String
    public var query: [String: String]
    public var body: Data?

    public init(method: String, path: String, query: [String: String] = [:], body: Data? = nil) {
        self.method = method
        self.path = path
        self.query = query
        self.body = body
    }
}

public struct ControlHTTPResponse: Sendable, Equatable {
    public var status: Int
    public var contentType: String
    public var body: String

    public init(status: Int, contentType: String = "application/json; charset=utf-8", body: String) {
        self.status = status
        self.contentType = contentType
        self.body = body
    }

    public static func json(_ status: Int, object: Any) -> ControlHTTPResponse {
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes]),
              let text = String(data: data, encoding: .utf8)
        else {
            return ControlHTTPResponse(status: 500, contentType: "text/plain; charset=utf-8", body: "encode failed")
        }
        return ControlHTTPResponse(status: status, body: text)
    }

    public static func text(_ status: Int, _ body: String) -> ControlHTTPResponse {
        ControlHTTPResponse(status: status, contentType: "text/plain; charset=utf-8", body: body)
    }
}

/// Loopback REST surface for health, doctor, workspaces, memory, tools, optional chat, and full MLX model serving (OpenAI & Ollama compatible).
public enum GrizzyClawControlAPI {
    public static func openAPIDocument() -> [String: Any] {
        [
            "openapi": "3.0.3",
            "info": [
                "title": "GrizzyClaw Control & Local MLX Server API",
                "version": "1.0.0",
                "description": "Loopback-only REST server providing native daemon control, workspace management, and OpenAI/Ollama compatible MLX model inference.",
            ],
            "paths": [
                "/health": ["get": ["summary": "Liveness"]],
                "/doctor": ["get": ["summary": "Local diagnostics JSON"]],
                "/v1/workspaces": ["get": ["summary": "List workspaces"]],
                "/v1/memory": ["get": ["summary": "Query workspace memory", "parameters": [["name": "workspace_id"], ["name": "q"]]]],
                "/v1/tools": ["get": ["summary": "List built-in tools"]],
                "/v1/chat": ["post": ["summary": "Send a chat message (requires registered handler)"]],
                "/v1/models": ["get": ["summary": "OpenAI: List available MLX models"]],
                "/v1/chat/completions": ["post": ["summary": "OpenAI: Create chat completion (supports streaming & tools)"]],
                "/v1/completions": ["post": ["summary": "OpenAI: Create text completion"]],
                "/v1/models/pull": ["post": ["summary": "Download MLX model from Hugging Face"]],
                "/api/tags": ["get": ["summary": "Ollama: List local models"]],
                "/api/version": ["get": ["summary": "Ollama: Server version"]],
                "/api/show": ["post": ["summary": "Ollama: Show model information"]],
                "/api/chat": ["post": ["summary": "Ollama: Chat completion"]],
                "/api/generate": ["post": ["summary": "Ollama: Text generation"]],
                "/api/ps": ["get": ["summary": "Ollama: Running models"]],
            ],
        ]
    }

    private static let chatLock = NSLock()
    private nonisolated(unsafe) static var _chatHandler: (@Sendable (String, String, String) async throws -> String)?

    /// Registers an async chat handler: `(workspaceId, userId, message) -> reply`.
    public static func setChatHandler(_ handler: (@Sendable (String, String, String) async throws -> String)?) {
        chatLock.lock()
        defer { chatLock.unlock() }
        _chatHandler = handler
    }

    public static func chatHandler() -> (@Sendable (String, String, String) async throws -> String)? {
        chatLock.lock()
        defer { chatLock.unlock() }
        return _chatHandler
    }

    public static func handle(_ request: ControlHTTPRequest) -> ControlHTTPResponse {
        let method = request.method.uppercased()
        let path = normalize(request.path)
        switch (method, path) {
        case ("GET", "/health"):
            return .json(200, object: ["status": "ok", "service": "grizzyclaw"])
        case ("GET", "/doctor"):
            let report = GrizzyClawDoctorService.buildReport()
            let enc = JSONEncoder()
            enc.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            do {
                let data = try enc.encode(report)
                return ControlHTTPResponse(status: 200, body: String(decoding: data, as: UTF8.self))
            } catch {
                return .text(500, "encode failed")
            }
        case ("GET", "/v1"), ("GET", "/v1/openapi.json"):
            return .json(200, object: openAPIDocument())
        case ("GET", "/v1/workspaces"):
            return listWorkspaces()
        case ("GET", "/v1/memory"):
            return queryMemory(query: request.query)
        case ("GET", "/v1/tools"):
            return listTools()

        // OpenAI Models
        case ("GET", "/v1/models"), ("GET", "/models"):
            return GrizzyClawMLXServerEngine.handleListModels()
        case _ where method == "GET" && path.hasPrefix("/v1/models/"):
            let modelId = String(path.dropFirst("/v1/models/".count))
            return GrizzyClawMLXServerEngine.handleGetModel(id: modelId)

        // Ollama tags & version
        case ("GET", "/api/tags"):
            return GrizzyClawMLXServerEngine.handleOllamaTags()
        case ("GET", "/api/version"):
            return GrizzyClawMLXServerEngine.handleOllamaVersion()
        case ("GET", "/api/ps"), ("POST", "/api/ps"):
            return GrizzyClawMLXServerEngine.handleOllamaTags()
        case ("POST", "/api/show"):
            return GrizzyClawMLXServerEngine.handleOllamaShow(body: request.body)

        case ("POST", "/v1/chat"):
            guard parseChatBody(request.body) != nil else {
                return .json(400, object: ["error": "workspace_id and message are required"])
            }
            if chatHandler() == nil {
                return .json(503, object: [
                    "error": "chat handler not registered",
                    "hint": "Start the GrizzyClaw app (native daemon) or call GrizzyClawControlAPI.setChatHandler.",
                ])
            }
            return .json(202, object: [
                "accepted": true,
                "async": true,
                "message": "POST /v1/chat is handled asynchronously by the HTTP server. Use handleAsync for a synchronous reply.",
                "handler_registered": true,
            ])
        default:
            if method != "GET", method != "POST", method != "DELETE", method != "HEAD" {
                return .text(405, "method not allowed")
            }
            return .text(404, "not found")
        }
    }

    /// Async dispatch: handles `/v1/chat`, `/v1/chat/completions`, `/v1/completions`, `/api/chat`, `/api/generate`, `/v1/models/pull`, etc.
    public static func handleAsync(_ request: ControlHTTPRequest) async -> ControlHTTPResponse {
        let method = request.method.uppercased()
        let path = normalize(request.path)

        switch (method, path) {
        case ("POST", "/v1/chat"):
            return await handleChat(request)
        case ("POST", "/v1/chat/completions"), ("POST", "/chat/completions"):
            return await GrizzyClawMLXServerEngine.handleChatCompletions(body: request.body)
        case ("POST", "/v1/completions"), ("POST", "/completions"):
            return await GrizzyClawMLXServerEngine.handleTextCompletions(body: request.body)
        case ("POST", "/api/chat"):
            return await GrizzyClawMLXServerEngine.handleOllamaChat(body: request.body)
        case ("POST", "/api/generate"):
            return await GrizzyClawMLXServerEngine.handleOllamaGenerate(body: request.body)
        case ("POST", "/v1/models/pull"), ("POST", "/api/pull"):
            return await GrizzyClawMLXServerEngine.handlePullModel(body: request.body)
        case _ where method == "DELETE" && path.hasPrefix("/v1/models/"):
            let modelId = String(path.dropFirst("/v1/models/".count))
            return await GrizzyClawMLXServerEngine.handleDeleteModel(modelId: modelId)
        case ("DELETE", "/api/delete"), ("POST", "/api/delete"):
            if let body = request.body,
               let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
               let name = (json["model"] as? String) ?? (json["name"] as? String) {
                return await GrizzyClawMLXServerEngine.handleDeleteModel(modelId: name)
            }
            return .json(400, object: ["error": "model or name required"])
        default:
            return handle(request)
        }
    }

    private static func handleChat(_ request: ControlHTTPRequest) async -> ControlHTTPResponse {
        guard let parsed = parseChatBody(request.body) else {
            return .json(400, object: ["error": "workspace_id and message are required"])
        }
        guard let handler = chatHandler() else {
            return .json(503, object: [
                "error": "chat handler not registered",
                "hint": "Start the GrizzyClaw app (native daemon) or call GrizzyClawControlAPI.setChatHandler.",
            ])
        }
        do {
            let reply = try await handler(parsed.workspaceId, parsed.userId, parsed.message)
            return .json(200, object: [
                "workspace_id": parsed.workspaceId,
                "user_id": parsed.userId,
                "reply": reply,
            ])
        } catch {
            return .json(500, object: ["error": error.localizedDescription])
        }
    }

    /// Parses `workspace_id` / `message` / `user_id` from a JSON chat body.
    public static func parseChatBody(_ data: Data?) -> (workspaceId: String, userId: String, message: String)? {
        guard let data,
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        let workspaceId = string(obj["workspace_id"]) ?? string(obj["session_id"]) ?? ""
        let message = string(obj["message"]) ?? ""
        let userId = string(obj["user_id"]) ?? SessionPersistence.defaultUserId
        guard !workspaceId.isEmpty, !message.isEmpty else { return nil }
        return (workspaceId, userId, message)
    }

    private static func listWorkspaces() -> ControlHTTPResponse {
        let url = GrizzyClawPaths.workspacesJSON
        guard FileManager.default.fileExists(atPath: url.path),
              let file = try? WorkspaceIndexLoader.loadFile(from: url)
        else {
            return .json(200, object: ["workspaces": [Any]()])
        }
        let rows: [[String: Any]] = file.workspaces.map { w in
            [
                "id": w.id,
                "name": w.name,
                "icon": w.icon ?? "",
                "message_count": w.messageCount ?? 0,
            ]
        }
        return .json(200, object: ["workspaces": rows])
    }

    private static func queryMemory(query: [String: String]) -> ControlHTTPResponse {
        let workspaceId = (query["workspace_id"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !workspaceId.isEmpty else {
            return .json(400, object: ["error": "workspace_id is required"])
        }
        let url = GrizzyClawPaths.workspacesJSON
        guard FileManager.default.fileExists(atPath: url.path),
              let file = try? WorkspaceIndexLoader.loadFile(from: url),
              let ws = file.workspaces.first(where: { $0.id == workspaceId })
        else {
            return .json(404, object: ["error": "workspace not found"])
        }
        let dbURL = ws.memoryDatabaseURL()
        let userId = query["user_id"] ?? SessionPersistence.defaultUserId
        let q = (query["q"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let items: [MemoryItemRow]
        do {
            if q.isEmpty {
                items = try WorkspaceMemorySQLite.listMemories(userId: userId, limit: 50, category: nil, dbURL: dbURL)
            } else {
                items = try WorkspaceMemorySQLite.searchMemories(userId: userId, query: q, dbURL: dbURL)
            }
        } catch {
            return .json(500, object: ["error": error.localizedDescription])
        }
        let rows: [[String: Any]] = items.map {
            [
                "id": $0.id,
                "content": $0.content,
                "category": $0.category,
                "user_id": $0.userId,
            ]
        }
        return .json(200, object: ["workspace_id": workspaceId, "items": rows])
    }

    private static func listTools() -> ControlHTTPResponse {
        let tools: [[String: Any]] = OsaurusParityToolDescriptors.tools.map {
            [
                "server": $0.server,
                "name": $0.name,
                "description": $0.description,
            ]
        }
        return .json(200, object: ["tools": tools])
    }

    private static func normalize(_ rawPath: String) -> String {
        let withoutQuery = rawPath.split(separator: "?").first.map(String.init) ?? rawPath
        if withoutQuery.count > 1, withoutQuery.hasSuffix("/") {
            return String(withoutQuery.dropLast())
        }
        return withoutQuery
    }

    private static func string(_ value: Any?) -> String? {
        guard let s = value as? String else { return nil }
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }
}
