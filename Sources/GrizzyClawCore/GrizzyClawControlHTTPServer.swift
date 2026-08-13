import Foundation
import NIOCore
import NIOHTTP1
import NIOPosix

/// Osaurus-style localhost HTTP control plane: `/health`, `/doctor`, `/v1/*`. No remote tunnel; bind defaults to loopback only.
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
        if head.method == .POST, path == "/v1/chat" {
            let channel = context.channel
            let loop = context.eventLoop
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
