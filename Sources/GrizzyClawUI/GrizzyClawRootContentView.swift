import AppKit
import GrizzyClawCore
import SwiftUI

/// Main window content: chat shell + shared session state.
public struct GrizzyClawRootContentView: View {
    @ObservedObject public var session: GrizzyClawSession
    /// Observed separately so `preferredColorScheme` and chrome update when Preferences saves YAML (`snapshot` publishes).
    @ObservedObject private var configStore: ConfigStore
    @Environment(\.openWindow) private var openWindow
    @State private var showSetupWizard = false

    public init(session: GrizzyClawSession) {
        self.session = session
        _configStore = ObservedObject(wrappedValue: session.configStore)
    }

    public var body: some View {
        rootWithNotificationShortcuts
    }

    private var rootWithWorkspaceSync: some View {
        themedMainShell
            .onChange(of: session.visualCanvasWindowOpen) { _, open in
                if open {
                    openWindow(id: "visualCanvas")
                } else {
                    grizzyCloseVisualCanvasWindow()
                }
            }
            .onAppear(perform: performRootOnAppear)
            .sheet(isPresented: $showSetupWizard) {
                LocalSetupWizardView(
                    configStore: configStore,
                    workspaceStore: session.workspaceStore,
                    selectedWorkspaceId: session.selectedWorkspaceId,
                    onFinished: { showSetupWizard = false }
                )
            }
            .onChange(of: session.selectedWorkspaceId) { _, newId in
                if let newId, let active = session.workspaceStore.index?.activeWorkspaceId, newId != active {
                    session.workspaceStore.persistActiveWorkspace(id: newId)
                }
                syncChatSessionWorkspace()
            }
            .onReceive(session.workspaceStore.$index) { _ in
                syncWorkspaceSelectionAfterLoad()
                syncChatSessionWorkspace()
            }
    }

    private var themedMainShell: some View {
        mainShell
            .preferredColorScheme(AppearanceTheme.resolvedColorScheme(for: configStore.snapshot.theme))
    }

    /// Notification shortcuts split from `body` so the compiler can type-check without timing out.
    private var rootWithNotificationShortcuts: some View {
        rootWithWorkspaceSync
            .onReceive(NotificationCenter.default.publisher(for: .grizzyReturnToBaseline)) { _ in
                session.workspaceStore.returnToBaselineWorkspace()
                session.selectedWorkspaceId = session.workspaceStore.index?.activeWorkspaceId
                syncChatSessionWorkspace()
            }
            .onReceive(NotificationCenter.default.publisher(for: .grizzyOpenWorkspacesWindow)) { _ in
                NotificationCenter.default.post(name: .grizzySelectMainNav, object: SidebarNav.workspaces.rawValue)
            }
            .onReceive(NotificationCenter.default.publisher(for: .grizzyOpenMemoryWindow)) { _ in
                NotificationCenter.default.post(name: .grizzySelectMainNav, object: SidebarNav.memory.rawValue)
            }
            .onReceive(NotificationCenter.default.publisher(for: .grizzyOpenSchedulerWindow)) { _ in
                NotificationCenter.default.post(name: .grizzySelectMainNav, object: SidebarNav.scheduler.rawValue)
            }
            .onReceive(NotificationCenter.default.publisher(for: .grizzyOpenBrowserWindow)) { _ in
                NotificationCenter.default.post(name: .grizzySelectMainNav, object: SidebarNav.browser.rawValue)
            }
            .onReceive(NotificationCenter.default.publisher(for: .grizzyOpenSessionsWindow)) { _ in
                NotificationCenter.default.post(name: .grizzySelectMainNav, object: SidebarNav.sessions.rawValue)
            }
            .onReceive(NotificationCenter.default.publisher(for: .grizzyOpenConversationHistoryWindow)) { _ in
                NotificationCenter.default.post(name: .grizzySelectMainNav, object: SidebarNav.conversationHistory.rawValue)
            }
            .onReceive(NotificationCenter.default.publisher(for: .grizzyOpenUsageDashboardWindow)) { _ in
                NotificationCenter.default.post(name: .grizzySelectMainNav, object: SidebarNav.usage.rawValue)
            }
            .onReceive(NotificationCenter.default.publisher(for: .grizzyOpenSwarmWindow)) { _ in
                NotificationCenter.default.post(name: .grizzySelectMainNav, object: SidebarNav.swarm.rawValue)
            }
            .onReceive(NotificationCenter.default.publisher(for: .grizzyOpenSubagentsWindow)) { _ in
                NotificationCenter.default.post(name: .grizzySelectMainNav, object: SidebarNav.subagents.rawValue)
            }
            .onReceive(NotificationCenter.default.publisher(for: .grizzyOpenWatchersWindow)) { _ in
                NotificationCenter.default.post(name: .grizzySelectMainNav, object: SidebarNav.watchers.rawValue)
            }
            .onReceive(NotificationCenter.default.publisher(for: .grizzyOpenPreferencesWindow)) { _ in
                openWindow(id: "preferences")
            }
            .onReceive(NotificationCenter.default.publisher(for: .grizzyOpenTriggersWindow)) { _ in
                NotificationCenter.default.post(name: .grizzySelectMainNav, object: SidebarNav.watchers.rawValue)
            }
            .onReceive(NotificationCenter.default.publisher(for: .grizzyRevealMainWindow)) { _ in
                AppActivationPolicy.enter()
                if let window = NSApp.windows.first(where: { $0.title.contains("Grizzy") || $0.isMainWindow || $0.isKeyWindow })
                    ?? NSApp.windows.first
                {
                    window.makeKeyAndOrderFront(nil)
                }
            }
    }

    private var mainShell: some View {
        GrizzyClawMainShell(
            workspaceStore: session.workspaceStore,
            configStore: configStore,
            scheduledTasksStore: session.scheduledTasksStore,
            watcherStore: session.watcherStore,
            chatSession: session.chatSession,
            statusBarStore: session.statusBarStore,
            visualCanvas: session.visualCanvas,
            guiChatPrefs: session.guiChatPrefs,
            selectedWorkspaceId: $session.selectedWorkspaceId,
            visualCanvasWindowOpen: $session.visualCanvasWindowOpen,
            openPreferencesWindow: {
                openWindow(id: "preferences")
            }
        )
    }

    /// Closes the Visual Canvas auxiliary window when the toolbar toggle turns off (title matches `Window("Visual Canvas", id: "visualCanvas")`).
    private func grizzyCloseVisualCanvasWindow() {
        let title = "Visual Canvas"
        for window in NSApplication.shared.windows where window.title == title {
            window.close()
        }
    }

    private func syncWorkspaceSelectionAfterLoad() {
        guard let idx = session.workspaceStore.index else {
            session.selectedWorkspaceId = nil
            return
        }
        if let s = session.selectedWorkspaceId, idx.workspaces.contains(where: { $0.id == s }) {
            return
        }
        session.selectedWorkspaceId = idx.activeWorkspaceId ?? idx.workspaces.first?.id
    }

    private func performRootOnAppear() {
        GrizzyClawLaunchDiagnostics.log("GrizzyClawRootContentView.onAppear")
        NSApplication.shared.activate(ignoringOtherApps: true)
        session.workspaceStore.reload()
        session.configStore.reload()
        session.scheduledTasksStore.reload()
        GrizzyClawNativeDaemonBootstrap.registerServicesIfNeeded(prefs: session.guiChatPrefs)
        // Local MCP subprocesses always exit when the app quits; restart rows that are still enabled in grizzyclaw.json.
        MCPAutoStart.startEnabledLocalServersIfNeeded(mcpServersFile: session.configStore.snapshot.mcpServersFile)
        syncWorkspaceSelectionAfterLoad()
        syncChatSessionWorkspace()
        QuickPromptPanelController.shared.install(session: session)
        if LocalSetupWizardGate.shouldShow() {
            showSetupWizard = true
        }
    }

    private func syncChatSessionWorkspace() {
        session.chatSession.syncWorkspace(
            selectedWorkspaceId: session.selectedWorkspaceId,
            config: session.configStore.snapshot
        )
    }
}
