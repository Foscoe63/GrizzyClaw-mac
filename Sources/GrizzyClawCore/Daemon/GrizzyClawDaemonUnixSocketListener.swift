import Foundation
import NIOCore
import NIOPosix

/// Binds `~/.grizzyclaw/daemon.sock` so status checks match the Python daemon layout.
public final class GrizzyClawDaemonUnixSocketListener: @unchecked Sendable {
    private let group: EventLoopGroup
    private var channel: Channel?
    private var eventLoopShutDown = false

    public init(eventLoopThreads: Int = 1) {
        self.group = MultiThreadedEventLoopGroup(numberOfThreads: max(1, eventLoopThreads))
    }

    deinit {
        // Event loops must be shut down in stop(); never block here (deadlocks app quit).
    }

    public func start(socketURL: URL = GrizzyClawPaths.daemonSocket) async throws {
        guard channel == nil else { return }
        try GrizzyClawPaths.ensureUserDataDirectoryExists()
        if FileManager.default.fileExists(atPath: socketURL.path) {
            try? FileManager.default.removeItem(at: socketURL)
        }

        let bootstrap = ServerBootstrap(group: group)
            .serverChannelOption(ChannelOptions.backlog, value: 64)
            .childChannelInitializer { channel in
                channel.pipeline.addHandler(DaemonUnixAcceptHandler())
            }

        channel = try await bootstrap.bind(unixDomainSocketPath: socketURL.path).get()
        GrizzyClawLog.info("native daemon socket at \(socketURL.path)")
    }

    public func stop() async throws {
        if let ch = channel {
            _ = try await ch.close()
            channel = nil
        }
        let path = GrizzyClawPaths.daemonSocket.path
        if FileManager.default.fileExists(atPath: path) {
            try? FileManager.default.removeItem(atPath: path)
        }
        try await shutDownEventLoopGroupIfNeeded()
    }

    private func shutDownEventLoopGroupIfNeeded() async throws {
        guard !eventLoopShutDown else { return }
        eventLoopShutDown = true
        try await group.shutdownGracefully()
    }
}

private final class DaemonUnixAcceptHandler: ChannelInboundHandler, @unchecked Sendable {
    typealias InboundIn = ByteBuffer
    typealias OutboundOut = ByteBuffer

    func channelActive(context: ChannelHandlerContext) {
        var buf = context.channel.allocator.buffer(capacity: 2)
        buf.writeString("OK")
        context.writeAndFlush(wrapOutboundOut(buf), promise: nil)
        context.close(promise: nil)
    }
}
