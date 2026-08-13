import Foundation

/// In-process native daemon (WebSocket gateway, Unix socket, WebChat). Replaces external `grizzyclaw daemon run`.
public actor GrizzyClawNativeDaemonController {
    public static let shared = GrizzyClawNativeDaemonController()

    private var unixSocket: GrizzyClawDaemonUnixSocketListener?
    private var gateway: GrizzyClawGatewayWebSocketServer?
    private var webChat: GrizzyClawWebChatHTTPServer?
    private var controlHTTP: GrizzyClawControlHTTPServer?
    private var sessionSendExecutor: (any GatewaySessionSendExecuting)?
    private var webChatBackend: (any WebChatServing)?
    private(set) public var isRunning = false
    public private(set) var lastError: String?

    private init() {}

    public func setSessionSendExecutor(_ executor: (any GatewaySessionSendExecuting)?) {
        sessionSendExecutor = executor
        installChatHandler(executor)
        Task {
            await GrizzyClawSubagentRegistry.shared.setExecutor(executor)
            await GrizzyClawTelegramPollingService.shared.setExecutor(executor)
        }
        if isRunning, let gw = gateway {
            gw.updateRouter(makeRouter())
        }
    }

    public func setWebChatBackend(_ backend: (any WebChatServing)?) {
        webChatBackend = backend
        webChat?.setBackend(backend)
    }

    public func start() async {
        guard !isRunning else { return }
        lastError = nil
        do {
            let router = makeRouter()
            let gw = GrizzyClawGatewayWebSocketServer(router: router)
            let sock = GrizzyClawDaemonUnixSocketListener()
            let chat = GrizzyClawWebChatHTTPServer()
            chat.setBackend(webChatBackend)
            let control = GrizzyClawControlHTTPServer()
            installChatHandler(sessionSendExecutor)

            try await sock.start()
            try await gw.start()
            try await chat.start()
            try await control.start()

            unixSocket = sock
            gateway = gw
            webChat = chat
            controlHTTP = control
            isRunning = true
            await GrizzyClawTelegramPollingService.shared.start()
            GrizzyClawLog.info("native daemon started")
        } catch {
            lastError = error.localizedDescription
            GrizzyClawLog.error("native daemon start failed: \(error.localizedDescription)")
            await stop()
        }
    }

    public func stop() async {
        await GrizzyClawTelegramPollingService.shared.stop()
        await GrizzyClawSubagentRegistry.shared.cancelAllActive()
        if let gw = gateway {
            try? await gw.stop()
        }
        if let chat = webChat {
            try? await chat.stop()
        }
        if let sock = unixSocket {
            try? await sock.stop()
        }
        if let control = controlHTTP {
            try? await control.stop()
        }
        gateway = nil
        webChat = nil
        unixSocket = nil
        controlHTTP = nil
        GrizzyClawControlAPI.setChatHandler(nil)
        isRunning = false
        // Remove orphaned socket files left after a crash or when stop is invoked without a live listener.
        Self.removeDaemonSocketFileIfPresent()
    }

    /// Deletes `~/.grizzyclaw/daemon.sock` when present (safe no-op if already gone).
    public static func removeDaemonSocketFileIfPresent() {
        let path = GrizzyClawPaths.daemonSocket.path
        guard FileManager.default.fileExists(atPath: path) else { return }
        try? FileManager.default.removeItem(atPath: path)
    }

    private func installChatHandler(_ executor: (any GatewaySessionSendExecuting)?) {
        guard let executor else {
            GrizzyClawControlAPI.setChatHandler(nil)
            return
        }
        GrizzyClawControlAPI.setChatHandler { workspaceId, userId, message in
            try await executor.handleSessionsSend(sessionId: workspaceId, userId: userId, message: message)
        }
    }

    private func makeRouter() -> GrizzyClawGatewayMessageRouter {
        let token: String?
        if let snap = try? UserConfigLoader.loadUserConfigIfPresent() {
            token = snap.gatewayAuthToken
        } else {
            token = nil
        }
        return GrizzyClawGatewayMessageRouter(
            gatewayAuthToken: token,
            sessionSendExecutor: sessionSendExecutor
        )
    }
}
