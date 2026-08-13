import CryptoKit
import Foundation
import NIOCore
import NIOHTTP1
import NIOPosix

/// WebSocket gateway on loopback (Python `ws://127.0.0.1:18789`).
public final class GrizzyClawGatewayWebSocketServer: @unchecked Sendable {
    private let group: EventLoopGroup
    private var channel: Channel?
    private var routerBox: RouterBox
    private var eventLoopShutDown = false

    public init(eventLoopThreads: Int = 2, router: GrizzyClawGatewayMessageRouter = GrizzyClawGatewayMessageRouter()) {
        self.group = MultiThreadedEventLoopGroup(numberOfThreads: max(1, eventLoopThreads))
        self.routerBox = RouterBox(router: router)
    }

    deinit {
        // Event loops must be shut down in stop(); never block here (deadlocks app quit).
    }

    public func updateRouter(_ router: GrizzyClawGatewayMessageRouter) {
        routerBox.replace(router)
    }

    public func start(
        host: String = "127.0.0.1",
        port: Int = GrizzyClawRuntimeConstants.gatewayWebSocketPort
    ) async throws {
        guard channel == nil else { return }
        let box = routerBox

        let bootstrap = ServerBootstrap(group: group)
            .serverChannelOption(ChannelOptions.backlog, value: 256)
            .childChannelInitializer { channel in
                channel.pipeline.addHandler(GatewayHTTPUpgradeHandler(routerBox: box))
            }

        channel = try await bootstrap.bind(host: host, port: port).get()
        GrizzyClawLog.info("native gateway listening on ws://\(host):\(port)")
    }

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
}

// MARK: - Router box

private final class RouterBox: @unchecked Sendable {
    private let lock = NSLock()
    private var router: GrizzyClawGatewayMessageRouter

    init(router: GrizzyClawGatewayMessageRouter) {
        self.router = router
    }

    func current() -> GrizzyClawGatewayMessageRouter {
        lock.lock()
        defer { lock.unlock() }
        return router
    }

    func replace(_ router: GrizzyClawGatewayMessageRouter) {
        lock.lock()
        defer { lock.unlock() }
        self.router = router
    }
}

// MARK: - HTTP upgrade + WebSocket frames

private final class GatewayHTTPUpgradeHandler: ChannelInboundHandler, RemovableChannelHandler, @unchecked Sendable {
    typealias InboundIn = ByteBuffer
    typealias OutboundOut = ByteBuffer

    private let routerBox: RouterBox
    private var buffer = ByteBuffer()

    init(routerBox: RouterBox) {
        self.routerBox = routerBox
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        var chunk = unwrapInboundIn(data)
        buffer.writeBuffer(&chunk)
        guard let request = buffer.getString(at: buffer.readerIndex, length: buffer.readableBytes) else { return }
        guard request.contains("\r\n\r\n") else { return }

        guard let wsKey = Self.extractWebSocketKey(from: request) else {
            respondHTTP(context: context, status: "400 Bad Request", body: "WebSocket upgrade required")
            return
        }

        let accept = Self.webSocketAccept(for: wsKey)
        var response = "HTTP/1.1 101 Switching Protocols\r\n"
        response += "Upgrade: websocket\r\n"
        response += "Connection: Upgrade\r\n"
        response += "Sec-WebSocket-Accept: \(accept)\r\n"
        response += "\r\n"
        var out = context.channel.allocator.buffer(capacity: response.utf8.count)
        out.writeString(response)
        context.writeAndFlush(wrapOutboundOut(out), promise: nil)

        buffer.clear()
        let pipeline = context.pipeline
        let box = routerBox
        _ = pipeline.removeHandler(self).flatMap { _ in
            pipeline.addHandler(GatewayWebSocketFrameHandler(routerBox: box))
        }
    }

    private func respondHTTP(context: ChannelHandlerContext, status: String, body: String) {
        var response = "HTTP/1.1 \(status)\r\n"
        response += "Content-Type: text/plain\r\n"
        response += "Content-Length: \(body.utf8.count)\r\n"
        response += "Connection: close\r\n\r\n"
        response += body
        var out = context.channel.allocator.buffer(capacity: response.utf8.count)
        out.writeString(response)
        context.writeAndFlush(wrapOutboundOut(out), promise: nil)
        context.close(promise: nil)
    }

    private static func extractWebSocketKey(from request: String) -> String? {
        for line in request.split(separator: "\r\n") {
            let lower = line.lowercased()
            if lower.hasPrefix("sec-websocket-key:") {
                return line.split(separator: ":", maxSplits: 1).dropFirst().first
                    .map { String($0).trimmingCharacters(in: .whitespaces) }
            }
        }
        return nil
    }

    private static func webSocketAccept(for key: String) -> String {
        let magic = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
        let digest = Insecure.SHA1.hash(data: Data((key + magic).utf8))
        return Data(digest).base64EncodedString()
    }
}

private final class GatewayWebSocketFrameHandler: ChannelInboundHandler, @unchecked Sendable {
    typealias InboundIn = ByteBuffer
    typealias OutboundOut = ByteBuffer

    private let routerBox: RouterBox
    private var pending = Data()
    private var assembler = WebSocketMessageAssembler()

    init(routerBox: RouterBox) {
        self.routerBox = routerBox
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        var chunk = unwrapInboundIn(data)
        if let bytes = chunk.readBytes(length: chunk.readableBytes) {
            pending.append(contentsOf: bytes)
        }
        while let frame = WebSocketFrameCodec.decodeNext(from: &pending) {
            handleFrame(frame, context: context)
        }
    }

    private func handleFrame(_ frame: WebSocketDecodedFrame, context: ChannelHandlerContext) {
        if frame.isPing {
            writeRaw(WebSocketFrameCodec.encodePong(frame.payload), context: context)
            return
        }
        if frame.isPong {
            return
        }
        if frame.isClose {
            writeRaw(WebSocketFrameCodec.encodeClose(), context: context)
            context.close(promise: nil)
            return
        }
        guard let complete = assembler.push(frame) else { return }
        let text: String?
        if complete.opcode == 0x1 || complete.opcode == 0x2 {
            text = String(data: complete.payload, encoding: .utf8)
        } else {
            return
        }
        guard let text else {
            let loop = context.eventLoop
            let channel = context.channel
            Self.sendJSON(["type": "error", "error": "Invalid UTF-8"], loop: loop, channel: channel)
            return
        }
        let box = routerBox
        let loop = context.eventLoop
        let channel = context.channel
        Task {
            await Self.handleIncomingText(text, routerBox: box, loop: loop, channel: channel)
        }
    }

    private func writeRaw(_ data: Data, context: ChannelHandlerContext) {
        var buf = context.channel.allocator.buffer(capacity: data.count)
        buf.writeBytes(data)
        context.writeAndFlush(wrapOutboundOut(buf), promise: nil)
    }

    private static func handleIncomingText(
        _ text: String,
        routerBox: RouterBox,
        loop: EventLoop,
        channel: Channel
    ) async {
        guard let data = text.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            sendJSON(["type": "error", "error": "Invalid JSON"], loop: loop, channel: channel)
            return
        }
        let router = routerBox.current()
        let result = await router.route(obj)
        switch result {
        case .reply(let payload):
            sendJSON(payload, loop: loop, channel: channel)
        case .error(let msg):
            sendJSON(["type": "error", "error": msg], loop: loop, channel: channel)
        }
    }

    private static func sendJSON(_ obj: [String: Any], loop: EventLoop, channel: Channel) {
        guard let data = try? JSONSerialization.data(withJSONObject: obj),
              let text = String(data: data, encoding: .utf8)
        else { return }
        let frame = encodeTextFrame(text)
        loop.execute {
            channel.writeAndFlush(frame, promise: nil)
        }
    }

    private static func encodeTextFrame(_ text: String) -> ByteBuffer {
        let data = WebSocketFrameCodec.encodeText(text)
        var buffer = ByteBufferAllocator().buffer(capacity: data.count)
        buffer.writeBytes(data)
        return buffer
    }
}
