import Foundation
import GrizzyClawCore
import GrizzyClawMLX

/// Registers gateway services and local MLX inference server when the app launches.
public enum GrizzyClawNativeDaemonBootstrap {
    @MainActor private static var didRegister = false

    @MainActor
    public static func registerServicesIfNeeded(prefs: GuiChatPrefsStore) {
        guard !didRegister else {
            GrizzyClawAgentRuntime.sharedToolGating = prefs
            return
        }
        didRegister = true
        GrizzyClawAgentRuntime.sharedToolGating = prefs
        GrizzyClawMLXServerEngine.setDelegate(MLXServerRunner.shared)

        let executor = GatewaySessionAgentExecutor(toolGating: prefs)
        let webChat = GrizzyClawWebChatService(executor: executor)
        let scheduledRunner = ScheduledTaskRunner(executor: executor)
        Task {
            if prefs.lastDiscovery == nil,
               let user = try? UserConfigLoader.loadUserConfigIfPresent(),
               let discovery = try? await MCPToolsDiscovery.discover(mcpServersFile: user.mcpServersFile)
            {
                await MainActor.run {
                    prefs.applyDiscovery(discovery)
                }
            }
            await GrizzyClawNativeDaemonController.shared.setSessionSendExecutor(executor)
            await GrizzyClawNativeDaemonController.shared.setWebChatBackend(webChat)
            await GrizzyClawScheduledTaskService.shared.setRunner(scheduledRunner)
            await GrizzyClawScheduledTaskService.shared.start()
            await GrizzyClawFolderWatcherService.shared.setRunner(FolderWatcherRunner(executor: executor))
            await GrizzyClawFolderWatcherService.shared.start()
            await NativeDaemonLauncher.autoStartIfConfigured()
            if let user = try? UserConfigLoader.loadUserConfigIfPresent() {
                await MacShellBootstrap.seedDefaultWhitelistIfNeeded(mcpServersFile: user.mcpServersFile)
            }
        }
    }
}
