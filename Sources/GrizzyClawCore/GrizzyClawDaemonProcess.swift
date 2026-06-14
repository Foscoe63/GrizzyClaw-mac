import Foundation

/// Starts and stops the in-app native daemon (replaces external `grizzyclaw` CLI).
public enum GrizzyClawDaemonProcess {
    /// Starts the native in-process daemon.
    public static func launchGrizzyClawDaemon(arguments: [String]) throws {
        let sub = arguments.first ?? "run"
        switch sub {
        case "run", "start":
            Task { await GrizzyClawNativeDaemonController.shared.start() }
        case "stop":
            Task { await GrizzyClawNativeDaemonController.shared.stop() }
        default:
            Task { await GrizzyClawNativeDaemonController.shared.start() }
        }
    }

    /// Stops the native daemon.
    public static func stopNativeDaemon() async {
        await GrizzyClawNativeDaemonController.shared.stop()
    }

    /// Whether the native daemon is running (Unix socket + gateway).
    public static var isNativeDaemonRunning: Bool {
        get async { await GrizzyClawNativeDaemonController.shared.isRunning }
    }
}
