import Foundation
import GrizzyClawCore

public enum NativeDaemonLauncher {
    public static func autoStartIfConfigured() async {
        guard let user = try? UserConfigLoader.loadUserConfigIfPresent(),
              user.autoStartNativeDaemonAtLaunch
        else { return }
        let running = await GrizzyClawNativeDaemonController.shared.isRunning
        guard !running else { return }
        await GrizzyClawNativeDaemonController.shared.start()
    }

    public static func startDaemon() async {
        await GrizzyClawNativeDaemonController.shared.start()
    }

    public static func stopDaemon() async {
        await GrizzyClawNativeDaemonController.shared.stop()
        GrizzyClawNativeDaemonController.removeDaemonSocketFileIfPresent()
    }
}
