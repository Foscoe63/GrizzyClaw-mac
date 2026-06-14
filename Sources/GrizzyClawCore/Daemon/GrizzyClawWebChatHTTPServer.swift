import Foundation
import NIOCore
import NIOHTTP1
import NIOPosix

/// Holds the active WebChat backend for HTTP handlers (set when the daemon starts).
public enum GrizzyClawWebChatBackendHolder {
    nonisolated(unsafe) public static var backend: (any WebChatServing)?
}

/// WebChat page and JSON API (`http://127.0.0.1:18788/chat`).
public final class GrizzyClawWebChatHTTPServer: @unchecked Sendable {
    private let group: EventLoopGroup
    private var channel: Channel?
    private var eventLoopShutDown = false

    public init(eventLoopThreads: Int = 1) {
        self.group = MultiThreadedEventLoopGroup(numberOfThreads: max(1, eventLoopThreads))
    }

    deinit {
        // Event loops must be shut down in stop(); never block here (deadlocks app quit).
    }

    public func setBackend(_ backend: (any WebChatServing)?) {
        GrizzyClawWebChatBackendHolder.backend = backend
    }

    public func start(
        host: String = "127.0.0.1",
        port: Int = GrizzyClawRuntimeConstants.webChatHTTPPort
    ) async throws {
        guard channel == nil else { return }

        let bootstrap = ServerBootstrap(group: group)
            .serverChannelOption(ChannelOptions.backlog, value: 64)
            .childChannelInitializer { channel in
                channel.pipeline.configureHTTPServerPipeline().flatMap {
                    channel.pipeline.addHandler(WebChatHTTPHandler())
                }
            }

        channel = try await bootstrap.bind(host: host, port: port).get()
        GrizzyClawLog.info("native webchat at http://\(host):\(port)/chat")
    }

    public func stop() async throws {
        if let ch = channel {
            _ = try await ch.close()
            channel = nil
        }
        GrizzyClawWebChatBackendHolder.backend = nil
        try await shutDownEventLoopGroupIfNeeded()
    }

    private func shutDownEventLoopGroupIfNeeded() async throws {
        guard !eventLoopShutDown else { return }
        eventLoopShutDown = true
        try await group.shutdownGracefully()
    }
}

private final class WebChatHTTPHandler: ChannelInboundHandler, RemovableChannelHandler, @unchecked Sendable {
    typealias InboundIn = HTTPServerRequestPart
    typealias OutboundOut = HTTPServerResponsePart

    private var requestHead: HTTPRequestHead?
    private var body = ByteBuffer()

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        let part = unwrapInboundIn(data)
        switch part {
        case .head(let head):
            requestHead = head
            body.clear()
        case .body(var chunk):
            body.writeBuffer(&chunk)
        case .end:
            guard let head = requestHead else {
                respondPlain(context: context, status: .badRequest, body: "bad request")
                return
            }
            handle(context: context, head: head, body: body)
            requestHead = nil
            body.clear()
        }
    }

    private func handle(context: ChannelHandlerContext, head: HTTPRequestHead, body: ByteBuffer) {
        let rawPath = head.uri.split(separator: "?").first.map(String.init) ?? head.uri
        let path =
            rawPath.hasSuffix("/") && rawPath.count > 1
            ? String(rawPath.dropLast())
            : rawPath

        switch (head.method, path) {
        case (.GET, "/chat"), (.GET, ""):
            respondHTML(context: context, status: .ok, body: Self.chatPageHTML)
        case (.GET, "/api/webchat/session"):
            handleSessionAPI(context: context)
        case (.GET, "/api/webchat/history"):
            handleHistoryAPI(context: context, uri: head.uri)
        case (.POST, "/api/webchat/send"):
            handleSendAPI(context: context, body: body)
        default:
            respondPlain(context: context, status: .notFound, body: "not found")
        }
    }

    private func handleSessionAPI(context: ChannelHandlerContext) {
        guard let backend = GrizzyClawWebChatBackendHolder.backend else {
            respondJSON(context: context, status: .serviceUnavailable, object: ["error": "WebChat backend not ready"])
            return
        }
        let loop = context.eventLoop
        let channel = context.channel
        Task {
            let sessionId = await backend.activeSessionId()
            Self.sendJSON(
                ["session_id": sessionId as Any, "user_id": "webchat_user"],
                status: .ok,
                loop: loop,
                channel: channel
            )
        }
    }

    private func handleHistoryAPI(context: ChannelHandlerContext, uri: String) {
        guard let backend = GrizzyClawWebChatBackendHolder.backend else {
            respondJSON(context: context, status: .serviceUnavailable, object: ["error": "WebChat backend not ready"])
            return
        }
        let querySessionId = queryValue(named: "session_id", in: uri)
        let loop = context.eventLoop
        let channel = context.channel
        Task {
            let sessionId: String?
            if let querySessionId, !querySessionId.isEmpty {
                sessionId = querySessionId
            } else {
                sessionId = await backend.activeSessionId()
            }
            guard let sessionId, !sessionId.isEmpty else {
                Self.sendJSON(["error": "session_id required"], status: .badRequest, loop: loop, channel: channel)
                return
            }
            do {
                let history = try await backend.history(sessionId: sessionId)
                Self.sendJSON(
                    ["session_id": sessionId, "history": history],
                    status: .ok,
                    loop: loop,
                    channel: channel
                )
            } catch {
                Self.sendJSON(
                    ["error": error.localizedDescription],
                    status: .internalServerError,
                    loop: loop,
                    channel: channel
                )
            }
        }
    }

    private func handleSendAPI(context: ChannelHandlerContext, body: ByteBuffer) {
        guard let backend = GrizzyClawWebChatBackendHolder.backend else {
            respondJSON(context: context, status: .serviceUnavailable, object: ["error": "WebChat backend not ready"])
            return
        }
        let raw = body.getString(at: body.readerIndex, length: body.readableBytes) ?? ""
        guard let data = raw.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            respondJSON(context: context, status: .badRequest, object: ["error": "invalid JSON body"])
            return
        }
        let message = (obj["message"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !message.isEmpty else {
            respondJSON(context: context, status: .badRequest, object: ["error": "message required"])
            return
        }
        let loop = context.eventLoop
        let channel = context.channel
        Task {
            let sessionId: String?
            if let sid = (obj["session_id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !sid.isEmpty {
                sessionId = sid
            } else {
                sessionId = await backend.activeSessionId()
            }
            guard let sessionId, !sessionId.isEmpty else {
                Self.sendJSON(["error": "No active workspace session"], status: .badRequest, loop: loop, channel: channel)
                return
            }
            do {
                let reply = try await backend.send(sessionId: sessionId, message: message)
                GrizzyClawSwarmActivityStore.appendLine("[webchat:\(sessionId)] \(String(message.prefix(120)))")
                Self.sendJSON(
                    ["session_id": sessionId, "reply": reply],
                    status: .ok,
                    loop: loop,
                    channel: channel
                )
            } catch {
                Self.sendJSON(
                    ["error": error.localizedDescription],
                    status: .internalServerError,
                    loop: loop,
                    channel: channel
                )
            }
        }
    }

    private func queryValue(named name: String, in uri: String) -> String? {
        guard let q = uri.split(separator: "?", maxSplits: 1).dropFirst().first else { return nil }
        for pair in q.split(separator: "&") {
            let parts = pair.split(separator: "=", maxSplits: 1)
            guard parts.count == 2, parts[0] == Substring(name) else { continue }
            return String(parts[1]).removingPercentEncoding
        }
        return nil
    }

    private func respondJSON(context: ChannelHandlerContext, status: HTTPResponseStatus, object: [String: Any]) {
        Self.sendJSON(object, status: status, loop: context.eventLoop, channel: context.channel)
    }

    private static func sendJSON(
        _ object: [String: Any],
        status: HTTPResponseStatus,
        loop: EventLoop,
        channel: Channel
    ) {
        guard let data = try? JSONSerialization.data(withJSONObject: object),
              let body = String(data: data, encoding: .utf8)
        else {
            sendText("json error", contentType: "text/plain; charset=utf-8", status: .internalServerError, loop: loop, channel: channel)
            return
        }
        sendText(body, contentType: "application/json; charset=utf-8", status: status, loop: loop, channel: channel)
    }

    private static func sendText(
        _ body: String,
        contentType: String,
        status: HTTPResponseStatus,
        loop: EventLoop,
        channel: Channel
    ) {
        loop.execute {
            var headers = HTTPHeaders()
            headers.add(name: "Content-Type", value: contentType)
            let data = Data(body.utf8)
            headers.add(name: "Content-Length", value: "\(data.count)")
            let head = HTTPResponseHead(version: .http1_1, status: status, headers: headers)
            channel.write(HTTPServerResponsePart.head(head), promise: nil)
            var buf = channel.allocator.buffer(capacity: data.count)
            buf.writeBytes(data)
            channel.write(HTTPServerResponsePart.body(.byteBuffer(buf)), promise: nil)
            channel.writeAndFlush(HTTPServerResponsePart.end(nil), promise: nil)
        }
    }

    private func respondHTML(context: ChannelHandlerContext, status: HTTPResponseStatus, body: String) {
        var headers = HTTPHeaders()
        headers.add(name: "Content-Type", value: "text/html; charset=utf-8")
        writeResponse(context: context, status: status, headers: headers, body: body)
    }

    private func respondPlain(context: ChannelHandlerContext, status: HTTPResponseStatus, body: String) {
        var headers = HTTPHeaders()
        headers.add(name: "Content-Type", value: "text/plain; charset=utf-8")
        writeResponse(context: context, status: status, headers: headers, body: body)
    }

    private func writeResponse(
        context: ChannelHandlerContext,
        status: HTTPResponseStatus,
        headers: HTTPHeaders,
        body: String
    ) {
        var h = headers
        let data = Data(body.utf8)
        h.add(name: "Content-Length", value: "\(data.count)")
        let head = HTTPResponseHead(version: .http1_1, status: status, headers: h)
        context.write(wrapOutboundOut(.head(head)), promise: nil)
        var buf = context.channel.allocator.buffer(capacity: data.count)
        buf.writeBytes(data)
        context.write(wrapOutboundOut(.body(.byteBuffer(buf))), promise: nil)
        context.writeAndFlush(wrapOutboundOut(.end(nil)), promise: nil)
    }

    private static let chatPageHTML = """
    <!DOCTYPE html>
    <html lang="en"><head>
    <meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
    <title>GrizzyClaw WebChat</title>
    <style>
    :root { color-scheme: light dark; font-family: -apple-system, system-ui, sans-serif; }
    body { max-width: 720px; margin: 0 auto; padding: 1rem; }
    #log { border: 1px solid #8884; border-radius: 8px; min-height: 320px; padding: .75rem; overflow-y: auto; white-space: pre-wrap; }
    .user { color: #0066cc; margin: .5rem 0; }
    .assistant { color: #22863a; margin: .5rem 0; }
    .meta { font-size: .85rem; opacity: .7; margin-bottom: .75rem; }
    form { display: flex; gap: .5rem; margin-top: .75rem; }
    input[type=text] { flex: 1; padding: .5rem; border-radius: 6px; border: 1px solid #8886; }
    button { padding: .5rem 1rem; border-radius: 6px; }
    </style></head><body>
    <h1>GrizzyClaw WebChat</h1>
    <p class="meta" id="meta">Loading session…</p>
    <div id="log"></div>
    <form id="form"><input id="msg" type="text" placeholder="Message…" autocomplete="off"><button type="submit">Send</button></form>
    <script>
    let sessionId = null;
    const log = document.getElementById('log');
    const meta = document.getElementById('meta');
    function append(role, text) {
      const d = document.createElement('div');
      d.className = role;
      d.textContent = (role === 'user' ? 'You: ' : 'Assistant: ') + text;
      log.appendChild(d);
      log.scrollTop = log.scrollHeight;
    }
    async function loadSession() {
      const r = await fetch('/api/webchat/session');
      const j = await r.json();
      sessionId = j.session_id;
      meta.textContent = sessionId ? ('Workspace session: ' + sessionId) : 'No active workspace — set one in the macOS app.';
      if (sessionId) await loadHistory();
    }
    async function loadHistory() {
      const r = await fetch('/api/webchat/history?session_id=' + encodeURIComponent(sessionId));
      const j = await r.json();
      log.innerHTML = '';
      (j.history || []).forEach(t => append(t.role === 'user' ? 'user' : 'assistant', t.content || ''));
    }
    document.getElementById('form').addEventListener('submit', async e => {
      e.preventDefault();
      const input = document.getElementById('msg');
      const text = input.value.trim();
      if (!text || !sessionId) return;
      input.value = '';
      append('user', text);
      const r = await fetch('/api/webchat/send', {
        method: 'POST',
        headers: {'Content-Type':'application/json'},
        body: JSON.stringify({session_id: sessionId, message: text})
      });
      const j = await r.json();
      if (j.error) { append('assistant', 'Error: ' + j.error); return; }
      if (j.reply) append('assistant', j.reply);
    });
    loadSession().catch(err => { meta.textContent = 'Failed to load: ' + err; });
    </script></body></html>
    """
}
