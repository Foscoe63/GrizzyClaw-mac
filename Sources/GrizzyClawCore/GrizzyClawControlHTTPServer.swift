import Foundation
import NIOCore
import NIOHTTP1
import NIOPosix

/// Osaurus & Ollama-style localhost HTTP server: `/health`, `/doctor`, `/v1/*`, `/api/*`. No remote tunnel; bind defaults to loopback only.
public final class GrizzyClawControlHTTPServer: @unchecked Sendable {
    public static var defaultPort: Int { GrizzyClawRuntimeConstants.controlHTTPPort }

    private let group: EventLoopGroup
    private var channel: Channel?
    private var bindDescription: String = ""
    private var eventLoopShutDown = false

    public init(eventLoopThreads: Int = 2) {
        self.group = MultiThreadedEventLoopGroup(numberOfThreads: max(1, eventLoopThreads))
    }

    deinit {
        // Event loops must be shut down in stop(); never block here (deadlocks app quit).
    }

    /// Binds `host:port` and serves until `stop()` is called.
    public func start(host: String = "127.0.0.1", port: Int = GrizzyClawRuntimeConstants.controlHTTPPort) async throws {
        guard channel == nil else { return }

        let bootstrap = ServerBootstrap(group: group)
            .serverChannelOption(ChannelOptions.backlog, value: 256)
            .childChannelInitializer { channel in
                channel.pipeline.configureHTTPServerPipeline().flatMap {
                    channel.pipeline.addHandler(GrizzyClawHTTP1Router())
                }
            }

        let ch = try await bootstrap.bind(host: host, port: port).get()
        channel = ch
        bindDescription = "\(host):\(port)"
    }

    /// Closes the listening socket and shuts down the event loop group.
    public func stop() async throws {
        if let ch = channel {
            _ = try await ch.close()
            channel = nil
        }
        try await shutDownEventLoopGroupIfNeeded()
    }

    private func shutDownEventLoopGroupIfNeeded() async throws {
        guard !eventLoopShutDown else { return }
        eventLoopShutDown = true
        try await group.shutdownGracefully()
    }

    public var listenDescription: String { bindDescription.isEmpty ? "not bound" : bindDescription }
}

// MARK: - HTTP/1 handler

private final class GrizzyClawHTTP1Router: ChannelInboundHandler, RemovableChannelHandler, @unchecked Sendable {
    typealias InboundIn = HTTPServerRequestPart
    typealias OutboundOut = HTTPServerResponsePart

    private var requestHead: HTTPRequestHead?
    private var bodyBuffer = ByteBuffer()

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        let part = unwrapInboundIn(data)
        switch part {
        case .head(let head):
            requestHead = head
            bodyBuffer.clear()
        case .body(var buf):
            bodyBuffer.writeBuffer(&buf)
        case .end:
            guard let head = requestHead else {
                respond(context: context, status: .badRequest, body: "bad request")
                return
            }
            handle(context: context, head: head)
            requestHead = nil
        }
    }

    private func handle(context: ChannelHandlerContext, head: HTTPRequestHead) {
        let rawPath = head.uri.split(separator: "?").first.map(String.init) ?? head.uri
        let path =
            rawPath.hasSuffix("/") && rawPath.count > 1
            ? String(rawPath.dropLast())
            : rawPath

        let query = Self.parseQuery(head.uri)
        let bodyData = bodyBuffer.readableBytes > 0 ? Data(bodyBuffer.readableBytesView) : nil
        let request = ControlHTTPRequest(
            method: head.method.rawValue,
            path: path,
            query: query,
            body: bodyData
        )

        let isAsyncPost = head.method == .POST && (
            path == "/v1/chat" ||
            path == "/v1/chat/completions" ||
            path == "/chat/completions" ||
            path == "/v1/completions" ||
            path == "/completions" ||
            path == "/api/chat" ||
            path == "/api/generate" ||
            path == "/v1/models/pull" ||
            path == "/api/pull" ||
            path == "/api/delete"
        )
        let isAsyncDelete = head.method == .DELETE && path.hasPrefix("/v1/models/")

        if isAsyncPost || isAsyncDelete {
            let channel = context.channel
            let loop = context.eventLoop

            // Check if client requested streaming SSE or NDJSON
            if head.method == .POST, let bodyData, let json = try? JSONSerialization.jsonObject(with: bodyData) as? [String: Any],
               let stream = json["stream"] as? Bool, stream {
                Task {
                    await Self.handleStreaming(path: path, json: json, channel: channel, loop: loop)
                }
                return
            }

            Task {
                let response = await GrizzyClawControlAPI.handleAsync(request)
                loop.execute {
                    Self.write(response: response, to: channel)
                }
            }
            return
        }

        let response = GrizzyClawControlAPI.handle(request)
        respondAPI(response: response, context: context)
    }

    private static func handleStreaming(
        path: String,
        json: [String: Any],
        channel: Channel,
        loop: EventLoop
    ) async {
        guard let runner = GrizzyClawMLXServerEngine.delegate() else {
            let errResponse = ControlHTTPResponse.json(503, object: ["error": "MLX inference runner not registered"])
            loop.execute { write(response: errResponse, to: channel) }
            return
        }

        let isOpenAI = path.contains("completions")
        let modelId = (json["model"] as? String) ?? "mlx-community/Ornith-1.5-35B-A3B-8bit"
        let temperature = (json["temperature"] as? Double) ?? 0.7
        let maxTokens = (json["max_tokens"] as? Int) ?? (json["max_completion_tokens"] as? Int)
        let tools = json["tools"] as? [[String: Any]]

        var messages: [LocalServerMessage] = []
        var systemPrompt: String?

        if let rawMsgs = json["messages"] as? [[String: Any]] {
            for item in rawMsgs {
                let r = (item["role"] as? String) ?? "user"
                let c = (item["content"] as? String) ?? ""
                if r == "system", systemPrompt == nil { systemPrompt = c }
                messages.append(LocalServerMessage(role: r, content: c))
            }
        } else if let prompt = json["prompt"] as? String {
            systemPrompt = json["system"] as? String
            messages.append(LocalServerMessage(role: "user", content: prompt))
        }

        loop.execute {
            var headers = HTTPHeaders()
            headers.add(name: "Content-Type", value: isOpenAI ? "text/event-stream; charset=utf-8" : "application/x-ndjson; charset=utf-8")
            headers.add(name: "Cache-Control", value: "no-cache")
            headers.add(name: "Connection", value: "keep-alive")
            let head = HTTPResponseHead(version: .http1_1, status: .ok, headers: headers)
            channel.writeAndFlush(HTTPServerResponsePart.head(head), promise: nil)
        }

        let completionId = "chatcmpl-" + UUID().uuidString.prefix(12)
        let created = Int(Date().timeIntervalSince1970)

        // Initial SSE chunk for OpenAI format
        if isOpenAI {
            let firstChunkDict: [String: Any] = [
                "id": completionId,
                "object": "chat.completion.chunk",
                "created": created,
                "model": modelId,
                "choices": [
                    [
                        "index": 0,
                        "delta": ["role": "assistant", "content": ""],
                        "finish_reason": NSNull(),
                    ],
                ],
            ]
            if let data = try? JSONSerialization.data(withJSONObject: firstChunkDict),
               let text = String(data: data, encoding: .utf8) {
                let chunkStr = "data: \(text)\n\n"
                loop.execute {
                    var buf = channel.allocator.buffer(capacity: chunkStr.utf8.count)
                    buf.writeString(chunkStr)
                    channel.writeAndFlush(HTTPServerResponsePart.body(.byteBuffer(buf)), promise: nil)
                }
            }
        }

        do {
            _ = try await runner.streamCompletion(
                modelId: modelId,
                messages: messages,
                temperature: temperature,
                maxTokens: maxTokens,
                systemPrompt: systemPrompt,
                tools: tools
            ) { token in
                let chunkPayload: String
                if isOpenAI {
                    let chunkDict: [String: Any] = [
                        "id": completionId,
                        "object": "chat.completion.chunk",
                        "created": created,
                        "model": modelId,
                        "choices": [
                            [
                                "index": 0,
                                "delta": ["content": token],
                                "finish_reason": NSNull(),
                            ],
                        ],
                    ]
                    if let d = try? JSONSerialization.data(withJSONObject: chunkDict),
                       let s = String(data: d, encoding: .utf8) {
                        chunkPayload = "data: \(s)\n\n"
                    } else {
                        chunkPayload = ""
                    }
                } else {
                    let dict: [String: Any] = [
                        "model": modelId,
                        "message": ["role": "assistant", "content": token],
                        "response": token,
                        "done": false,
                    ]
                    if let d = try? JSONSerialization.data(withJSONObject: dict),
                       let s = String(data: d, encoding: .utf8) {
                        chunkPayload = s + "\n"
                    } else {
                        chunkPayload = ""
                    }
                }

                if !chunkPayload.isEmpty {
                    loop.execute {
                        var buf = channel.allocator.buffer(capacity: chunkPayload.utf8.count)
                        buf.writeString(chunkPayload)
                        channel.writeAndFlush(HTTPServerResponsePart.body(.byteBuffer(buf)), promise: nil)
                    }
                }
            }

            // Finish chunks
            let finalPayload: String
            if isOpenAI {
                let finishDict: [String: Any] = [
                    "id": completionId,
                    "object": "chat.completion.chunk",
                    "created": created,
                    "model": modelId,
                    "choices": [
                        [
                            "index": 0,
                            "delta": [String: Any](),
                            "finish_reason": "stop",
                        ],
                    ],
                ]
                var s = ""
                if let d = try? JSONSerialization.data(withJSONObject: finishDict),
                   let txt = String(data: d, encoding: .utf8) {
                    s += "data: \(txt)\n\n"
                }
                s += "data: [DONE]\n\n"
                finalPayload = s
            } else {
                let dict: [String: Any] = [
                    "model": modelId,
                    "done": true,
                ]
                if let d = try? JSONSerialization.data(withJSONObject: dict),
                   let txt = String(data: d, encoding: .utf8) {
                    finalPayload = txt + "\n"
                } else {
                    finalPayload = ""
                }
            }

            loop.execute {
                if !finalPayload.isEmpty {
                    var buf = channel.allocator.buffer(capacity: finalPayload.utf8.count)
                    buf.writeString(finalPayload)
                    channel.writeAndFlush(HTTPServerResponsePart.body(.byteBuffer(buf)), promise: nil)
                }
                channel.writeAndFlush(HTTPServerResponsePart.end(nil), promise: nil)
            }
        } catch {
            loop.execute {
                channel.writeAndFlush(HTTPServerResponsePart.end(nil), promise: nil)
            }
        }
    }

    private static func parseQuery(_ uri: String) -> [String: String] {
        guard let qIndex = uri.firstIndex(of: "?") else { return [:] }
        let q = uri[uri.index(after: qIndex)...]
        var out: [String: String] = [:]
        for part in q.split(separator: "&") {
            let pair = part.split(separator: "=", maxSplits: 1)
            guard let key = pair.first else { continue }
            let rawValue = pair.count > 1 ? String(pair[1]) : ""
            let decodedKey = key.removingPercentEncoding ?? String(key)
            let decodedValue = rawValue.removingPercentEncoding ?? rawValue
            out[decodedKey] = decodedValue
        }
        return out
    }

    private func respondAPI(response: ControlHTTPResponse, context: ChannelHandlerContext) {
        Self.write(response: response, to: context.channel)
    }

    private static func write(response: ControlHTTPResponse, to channel: Channel) {
        let status = HTTPResponseStatus(statusCode: response.status)
        var headers = HTTPHeaders()
        headers.add(name: "Content-Type", value: response.contentType)
        let data = Data(response.body.utf8)
        headers.add(name: "Content-Length", value: "\(data.count)")
        let head = HTTPResponseHead(version: .http1_1, status: status, headers: headers)
        channel.write(HTTPServerResponsePart.head(head), promise: nil)
        var buf = channel.allocator.buffer(capacity: data.count)
        buf.writeBytes(data)
        channel.write(HTTPServerResponsePart.body(.byteBuffer(buf)), promise: nil)
        channel.writeAndFlush(HTTPServerResponsePart.end(nil), promise: nil)
    }

    private func respondJSON(context: ChannelHandlerContext, status: HTTPResponseStatus, string: String) {
        var headers = HTTPHeaders()
        headers.add(name: "Content-Type", value: "application/json; charset=utf-8")
        let data = Data(string.utf8)
        headers.add(name: "Content-Length", value: "\(data.count)")
        let head = HTTPResponseHead(version: .http1_1, status: status, headers: headers)
        context.write(wrapOutboundOut(.head(head)), promise: nil)
        var buf = context.channel.allocator.buffer(capacity: data.count)
        buf.writeBytes(data)
        context.write(wrapOutboundOut(.body(.byteBuffer(buf))), promise: nil)
        context.writeAndFlush(wrapOutboundOut(.end(nil)), promise: nil)
    }

    private func respond(context: ChannelHandlerContext, status: HTTPResponseStatus, body: String) {
        let data = Data(body.utf8)
        var headers = HTTPHeaders()
        headers.add(name: "Content-Type", value: "text/plain; charset=utf-8")
        headers.add(name: "Content-Length", value: "\(data.count)")
        let head = HTTPResponseHead(version: .http1_1, status: status, headers: headers)
        context.write(wrapOutboundOut(.head(head)), promise: nil)
        var buf = context.channel.allocator.buffer(capacity: data.count)
        buf.writeBytes(data)
        context.write(wrapOutboundOut(.body(.byteBuffer(buf))), promise: nil)
        context.writeAndFlush(wrapOutboundOut(.end(nil)), promise: nil)
    }
}
