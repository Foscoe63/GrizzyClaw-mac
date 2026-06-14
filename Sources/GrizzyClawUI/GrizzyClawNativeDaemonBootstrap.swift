import Foundation
import GrizzyClawCore

/// Registers gateway services when the app launches.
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
        let executor = GatewaySessionAgentExecutor(toolGating: prefs)
        let webChat = GrizzyClawWebChatService(executor: executor)
        let scheduledRunner = ScheduledTaskRunner(executor: executor)
        Task {
            await GrizzyClawNativeDaemonController.shared.setSessionSendExecutor(executor)
            await GrizzyClawNativeDaemonController.shared.setWebChatBackend(webChat)
            await GrizzyClawScheduledTaskService.shared.setRunner(scheduledRunner)
            await GrizzyClawScheduledTaskService.shared.start()
            await GrizzyClawFolderWatcherService.shared.setRunner(FolderWatcherRunner(executor: executor))
            await GrizzyClawFolderWatcherService.shared.start()
            await NativeDaemonLauncher.autoStartIfConfigured()
        }
    }
}
