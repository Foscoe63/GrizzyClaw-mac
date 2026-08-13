import AppKit
import Combine
import GrizzyClawCore
import SwiftUI

extension Notification.Name {
    /// Posted from the app menu to activate the baseline workspace.
    public static let grizzyReturnToBaseline = Notification.Name("GrizzyClaw.returnToBaseline")
    /// Open the Workspaces window (menu / shortcuts when `openWindow` is not in environment).
    public static let grizzyOpenWorkspacesWindow = Notification.Name("GrizzyClaw.openWorkspacesWindow")
    /// Open the Memory window (Python `MemoryDialog` parity).
    public static let grizzyOpenMemoryWindow = Notification.Name("GrizzyClaw.openMemoryWindow")
    /// Open the Scheduler window (Python `SchedulerDialog` parity).
    public static let grizzyOpenSchedulerWindow = Notification.Name("GrizzyClaw.openSchedulerWindow")
    /// Open the Browser window (Python `BrowserDialog` parity).
    public static let grizzyOpenBrowserWindow = Notification.Name("GrizzyClaw.openBrowserWindow")
    /// Open the Sessions window (Python `SessionsDialog` parity).
    public static let grizzyOpenSessionsWindow = Notification.Name("GrizzyClaw.openSessionsWindow")
    /// Open the Conversation history window (`conversation_history_dialog.py` parity).
    public static let grizzyOpenConversationHistoryWindow = Notification.Name("GrizzyClaw.openConversationHistoryWindow")
    /// Open the Usage dashboard (`usage_dashboard_dialog.py` parity).
    public static let grizzyOpenUsageDashboardWindow = Notification.Name("GrizzyClaw.openUsageDashboardWindow")
    /// Open the Swarm activity window (Python `SwarmActivityDialog` parity).
    public static let grizzyOpenSwarmWindow = Notification.Name("GrizzyClaw.openSwarmWindow")
    /// Open the Sub-agents window (Python `SubagentsDialog` parity).
    public static let grizzyOpenSubagentsWindow = Notification.Name("GrizzyClaw.openSubagentsWindow")
    /// Open the Folder Watchers window (Python **Watchers** dialog parity; `~/.grizzyclaw/watchers/`).
    public static let grizzyOpenWatchersWindow = Notification.Name("GrizzyClaw.openWatchersWindow")
    /// Open the Preferences window (Python `SettingsDialog` / `Preferences` title parity).
    public static let grizzyOpenPreferencesWindow = Notification.Name("GrizzyClaw.openPreferencesWindow")
    public static let grizzyOpenTriggersWindow = Notification.Name("GrizzyClaw.openTriggersWindow")
    /// Toggle main window left sidebar visibility (menu View → Sidebar).
    public static let grizzyToggleMainSidebar = Notification.Name("GrizzyClaw.toggleMainSidebar")
    /// Bring the main chat window forward (menu bar extra).
    public static let grizzyRevealMainWindow = Notification.Name("GrizzyClaw.revealMainWindow")
    /// Select a main-window inspector destination (`SidebarNav.rawValue`).
    public static let grizzySelectMainNav = Notification.Name("GrizzyClaw.selectMainNav")
}

/// Main window + Workspaces window + menu commands (shared by the Xcode app and `swift run` executable).
public struct GrizzyClawRootScene: Scene {
    @StateObject private var session = GrizzyClawSession()

    public init() {}

    public var body: some Scene {
        WindowGroup {
            GrizzyClawRootContentView(session: session)
        }
        .defaultSize(width: 1300, height: 850)
        .commands {
            GrizzyClawMenuCommands()
        }

        MenuBarExtra("GrizzyClaw", systemImage: "pawprint.fill") {
            Button("Show GrizzyClaw") {
                NotificationCenter.default.post(name: .grizzyRevealMainWindow, object: nil)
                AppActivationPolicy.enter()
            }
            Button("Preferences…") {
                NotificationCenter.default.post(name: .grizzyOpenPreferencesWindow, object: nil)
            }
            Divider()
            Button(AppActivationPolicy.hideDockWhenInactive ? "Show in Dock" : "Hide Dock icon when idle") {
                AppActivationPolicy.hideDockWhenInactive = !AppActivationPolicy.hideDockWhenInactive
            }
            Divider()
            Button("Quit GrizzyClaw") {
                NSApp.terminate(nil)
            }
        }

        Window("Preferences", id: "preferences") {
            PreferencesMainView(
                configStore: session.configStore,
                workspaceStore: session.workspaceStore,
                guiChatPrefs: session.guiChatPrefs
            )
            .environmentObject(session.statusBarStore)
            .id(session.configStore.snapshot.theme)
            .frame(minWidth: 700, minHeight: 550)
            .onAppear {
                session.configStore.reload()
                session.workspaceStore.reload()
            }
        }
        .defaultSize(width: 780, height: 600)

        /// Visual Canvas: separate window (not split beside chat). Open/close from chat toolbar; auto-opens when the agent pushes canvas content.
        Window("Visual Canvas", id: "visualCanvas") {
            AppThemedWindowRoot(configStore: session.configStore) {
                VisualCanvasWindowContent(
                    model: session.visualCanvas,
                    onWindowWillClose: {
                        session.visualCanvasWindowOpen = false
                    }
                )
                .frame(minWidth: 480, minHeight: 440)
            }
        }
        .defaultSize(width: 720, height: 620)
    }
}
