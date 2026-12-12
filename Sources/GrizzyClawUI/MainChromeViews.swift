import AppKit
import GrizzyClawCore
import SwiftUI

// MARK: - Sidebar (parity with Python `SidebarWidget` + `GrizzyClawApp.setup_ui`)

/// Primary navigation — matches `main_window.py` sidebar order and labels (plus Watchers for native).
enum SidebarNav: String, CaseIterable, Identifiable {
    case chat
    case workspaces
    case memory
    case scheduler
    case browser
    case sessions
    case swarm
    case agentFlowBuilder
    case subagents
    case conversationHistory
    case usage
    case watchers
    case localModels
    case documentIndex
    case settings

    var id: String { rawValue }

    var emoji: String {
        switch self {
        case .chat: return "💬"
        case .workspaces: return "🗂️"
        case .memory: return "🧠"
        case .scheduler: return "⏰"
        case .browser: return "🌐"
        case .sessions: return "👥"
        case .swarm: return "🐝"
        case .agentFlowBuilder: return "🔀"
        case .subagents: return "🤖"
        case .conversationHistory: return "📜"
        case .usage: return "📊"
        case .watchers: return "👁️"
        case .localModels: return "💾"
        case .documentIndex: return "📑"
        case .settings: return "⚙️"
        }
    }

    var title: String {
        switch self {
        case .chat: return "Chat"
        case .workspaces: return "Workspaces"
        case .memory: return "Memory"
        case .scheduler: return "Scheduler"
        case .browser: return "Browser"
        case .sessions: return "Sessions"
        case .swarm: return "Swarm activity"
        case .agentFlowBuilder: return "Agent Flows"
        case .subagents: return "Sub-agents"
        case .conversationHistory: return "Conversation history"
        case .usage: return "Usage"
        case .watchers: return "Watchers"
        case .localModels: return "Local Models"
        case .documentIndex: return "Document Index"
        case .settings: return "Settings"
        }
    }

    /// Chat-first chrome: only Chat + Settings stay in the primary list.
    static var primaryCases: [SidebarNav] { [.chat, .settings] }

    /// Tools under More — each replaces the main content area (full width), not a trailing pane.
    static var moreCases: [SidebarNav] {
        allCases.filter { !primaryCases.contains($0) }
    }

    /// True when this destination owns the main column (not chat, not Settings which opens Preferences).
    var replacesMainContent: Bool {
        self != .chat && self != .settings
    }
}

/// Left column: logo, MENU, nav pills, workspace list, status — ~240pt like Python.
struct GrizzyClawSidebarChrome: View {
    @Environment(\.colorScheme) private var colorScheme

    @Binding var selectedNav: SidebarNav
    @State private var moreExpanded = false
    @ObservedObject var workspaceStore: WorkspaceStore
    @Binding var selectedWorkspaceId: String?
    /// `config.yaml` `theme` — drives sidebar chrome for named palettes (Nord, Dracula, …).
    var themeName: String

    private let sidebarWidth: CGFloat = 240

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            logoRow
                .padding(.horizontal, 16)
                .padding(.top, 20)
                .padding(.bottom, 8)

            Text("MENU")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(AppearanceTheme.sidebarSectionLabel(theme: themeName, colorScheme: colorScheme))
                .padding(.leading, 28)
                .padding(.top, 22)
                .padding(.bottom, 8)

            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(SidebarNav.primaryCases) { nav in
                        sidebarNavButton(nav)
                    }
                    DisclosureGroup(isExpanded: Binding(
                        get: { moreExpanded || SidebarNav.moreCases.contains(selectedNav) },
                        set: { moreExpanded = $0 }
                    )) {
                        ForEach(SidebarNav.moreCases) { nav in
                            sidebarNavButton(nav)
                        }
                    } label: {
                        Text("More")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 4)
                }
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.visible, axes: .vertical)
            .frame(minHeight: 0, maxHeight: .infinity)

            Divider()
                .opacity(0.6)

            Text("AGENTS")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(AppearanceTheme.sidebarSectionLabel(theme: themeName, colorScheme: colorScheme))
                .padding(.leading, 28)
                .padding(.top, 12)
                .padding(.bottom, 8)

            agentList
                .frame(minHeight: 140, idealHeight: 200, maxHeight: 280)
        }
        .frame(width: sidebarWidth)
        .frame(maxHeight: .infinity)
        .background(sidebarBackground)
        .overlay(alignment: .trailing) {
            Rectangle()
                .fill(borderColor)
                .frame(width: 1)
        }
        .overlay(alignment: .trailing) {
            if themeName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "neon" {
                LinearGradient(
                    colors: [Color(red: 1, green: 0, blue: 1).opacity(0.45), .clear],
                    startPoint: .trailing,
                    endPoint: .leading
                )
                .frame(width: 4)
                .allowsHitTesting(false)
            }
        }
    }

    private var logoRow: some View {
        HStack(alignment: .center, spacing: 6) {
            Text("🐻")
                .font(.system(size: 28))
            Text("Grizzy")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(AppearanceTheme.primaryText(theme: themeName, colorScheme: colorScheme))
            Text("Claw")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(AppearanceTheme.brandAccent(theme: themeName))
            Spacer()
        }
    }

    /// Parity with Python `apply_appearance_settings` + named theme palettes (`AppearanceTheme`).
    private var sidebarBackground: Color {
        AppearanceTheme.sidebarBackground(theme: themeName, colorScheme: colorScheme)
    }

    private var borderColor: Color {
        AppearanceTheme.sidebarBorder(theme: themeName, colorScheme: colorScheme)
    }

    private func sidebarNavButton(_ nav: SidebarNav) -> some View {
        let selected = selectedNav == nav
        let accent = AppearanceTheme.accentColor(theme: themeName)
        let selectedBg = AppearanceTheme.sidebarSelectedBackground(theme: themeName) ?? accent
        return Button {
            selectedNav = nav
        } label: {
            HStack(spacing: 8) {
                Text(nav.emoji)
                Text(nav.title)
                    .font(.system(size: 14))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 40)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(selected ? selectedBg : Color.clear)
                    .overlay {
                        if selected, themeName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "neon" {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(accent.opacity(0.55), lineWidth: 1)
                        }
                    }
            )
            .foregroundStyle(
                selected
                    ? Color.white
                    : AppearanceTheme.sidebarMutedText(theme: themeName, colorScheme: colorScheme)
            )
        }
        .buttonStyle(.plain)
        .contentShape(Rectangle())
        .accessibilityLabel(Text(nav.title))
        .accessibilityHint(Text("Navigate to \(nav.title)"))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var agentList: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                if let idx = workspaceStore.index {
                    ForEach(idx.workspaces) { ws in
                        agentChip(ws: ws, active: ws.id == (selectedWorkspaceId ?? idx.activeWorkspaceId))
                    }
                } else if workspaceStore.isReloading {
                    ProgressView()
                        .controlSize(.small)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                } else {
                    Text("No agents yet")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 12)
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.visible, axes: .vertical)
    }

    private func activateAgent(_ ws: WorkspaceRecord) {
        selectedWorkspaceId = ws.id
        workspaceStore.persistActiveWorkspace(id: ws.id)
        selectedNav = .chat
    }

    private func agentChip(ws: WorkspaceRecord, active: Bool) -> some View {
        let accent = AppearanceTheme.accentColor(theme: themeName)
        let selectedBg = AppearanceTheme.sidebarSelectedBackground(theme: themeName) ?? accent
        return Button {
            activateAgent(ws)
        } label: {
            HStack(spacing: 6) {
                Text(ws.icon ?? "🤖")
                Text(ws.name)
                    .font(.system(size: 13))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 36)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(active ? selectedBg : Color.clear)
            )
            .foregroundStyle(
                active
                    ? Color.white
                    : AppearanceTheme.sidebarMutedText(theme: themeName, colorScheme: colorScheme)
            )
        }
        .buttonStyle(.plain)
        .help("Switch chat to \(ws.name)")
        .contextMenu {
            Button("Chat with this agent") {
                activateAgent(ws)
            }
            Button("Agent settings…") {
                selectedWorkspaceId = ws.id
                workspaceStore.persistActiveWorkspace(id: ws.id)
                selectedNav = .workspaces
            }
        }
    }
}

/// Full-width status bar at the bottom.
/// Parity with Python `QStatusBar` style and behavior.
struct GrizzyClawStatusBar: View {
    @ObservedObject var store: StatusBarStore
    /// Active workspace work folder (`work_folder_path`) — Cursor-style “Connected in … at …”.
    var workFolderPath: String
    var themeName: String
    @Environment(\.colorScheme) private var colorScheme

    private var primaryMuted: Color {
        colorScheme == .dark ? .white.opacity(0.7) : Color(red: 0.24, green: 0.24, blue: 0.26)
    }

    private var secondaryMuted: Color {
        colorScheme == .dark ? .white.opacity(0.55) : Color(red: 0.42, green: 0.42, blue: 0.44)
    }

    private var tertiaryMuted: Color {
        colorScheme == .dark ? .white.opacity(0.45) : Color(red: 0.56, green: 0.56, blue: 0.58)
    }

    private var barBackground: Color {
        AppearanceTheme.statusBarBackground(theme: themeName, colorScheme: colorScheme)
    }

    private var connectionRow: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            if workFolderPath.isEmpty {
                Text("Connected in GrizzyClaw")
                    .foregroundStyle(primaryMuted)
                Text(" — no project folder")
                    .foregroundStyle(secondaryMuted)
            } else {
                Text("Connected in GrizzyClaw at ")
                    .foregroundStyle(primaryMuted)
                Text(workFolderPath)
                    .foregroundStyle(secondaryMuted)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                    .help(workFolderPath)
            }
        }
        .font(.system(size: 12))
    }

    private var ephemeralMessage: Bool {
        store.statusMessage != "Ready"
    }

    var body: some View {
        VStack(spacing: 0) {
            Divider()
                .background(colorScheme == .dark ? Color.black.opacity(0.3) : Color(red: 0.90, green: 0.90, blue: 0.92))

            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: ephemeralMessage ? 3 : 0) {
                    connectionRow
                    if ephemeralMessage {
                        Text(store.statusMessage)
                            .font(.system(size: 11))
                            .foregroundStyle(tertiaryMuted)
                            .lineLimit(2)
                    }
                }
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)

                Text(store.sessionStatus)
                    .font(.system(size: 12))
                    .foregroundStyle(colorScheme == .dark ? .white.opacity(0.5) : Color(red: 0.56, green: 0.56, blue: 0.58))
                    .lineLimit(1)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, ephemeralMessage ? 5 : 6)
            .frame(minHeight: ephemeralMessage ? 38 : 28)
            .background(barBackground)
        }
    }
}

// MARK: - Placeholders (Python app features not in native yet)

struct NativeFeaturePlaceholder: View {
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "hammer")
                .font(.system(size: 40))
                .foregroundStyle(.secondary)
            Text(title)
                .font(.title2.weight(.semibold))
            Text(message)
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Main shell

/// UserDefaults key for main-window sidebar visibility (`AppStorage` + View menu).
enum MainChromeSidebarStorage {
    static let visibleKey = "grizzy.mainSidebarVisible"
}

/// Horizontal layout matching Python: fixed sidebar + main content (`QHBoxLayout` + splitter for chat).
public struct GrizzyClawMainShell: View {
    @ObservedObject var workspaceStore: WorkspaceStore
    @ObservedObject var configStore: ConfigStore
    @ObservedObject var scheduledTasksStore: ScheduledTasksStore
    @ObservedObject var watcherStore: WatcherStore
    @ObservedObject var chatSession: ChatSessionModel
    @ObservedObject var statusBarStore: StatusBarStore
    @ObservedObject var visualCanvas: VisualCanvasModel
    @ObservedObject var guiChatPrefs: GuiChatPrefsStore
    @Binding var selectedWorkspaceId: String?
    /// Bound to `GrizzyClawSession.visualCanvasWindowOpen`; drives the separate Visual Canvas window.
    @Binding var visualCanvasWindowOpen: Bool
    var openPreferencesWindow: () -> Void

    @State private var selectedNav: SidebarNav = .chat
    @State private var commandPaletteVisible = false
    @AppStorage(MainChromeSidebarStorage.visibleKey) private var sidebarVisible = true

    public init(
        workspaceStore: WorkspaceStore,
        configStore: ConfigStore,
        scheduledTasksStore: ScheduledTasksStore,
        watcherStore: WatcherStore,
        chatSession: ChatSessionModel,
        statusBarStore: StatusBarStore,
        visualCanvas: VisualCanvasModel,
        guiChatPrefs: GuiChatPrefsStore,
        selectedWorkspaceId: Binding<String?>,
        visualCanvasWindowOpen: Binding<Bool>,
        openPreferencesWindow: @escaping () -> Void
    ) {
        self.workspaceStore = workspaceStore
        self.configStore = configStore
        self.scheduledTasksStore = scheduledTasksStore
        self.watcherStore = watcherStore
        self.chatSession = chatSession
        self.statusBarStore = statusBarStore
        self.visualCanvas = visualCanvas
        self.guiChatPrefs = guiChatPrefs
        self._selectedWorkspaceId = selectedWorkspaceId
        self._visualCanvasWindowOpen = visualCanvasWindowOpen
        self.openPreferencesWindow = openPreferencesWindow
    }

    /// Work folder for the selected workspace (`work_folder_path`), for the bottom-left connection line.
    private var statusBarWorkFolderPath: String {
        guard let id = selectedWorkspaceId,
              let ws = workspaceStore.index?.workspaces.first(where: { $0.id == id }) else {
            return ""
        }
        return ws.workFolderPath
    }

    public var body: some View {
        VStack(spacing: 0) {
            chromeSplit
                .animation(.easeInOut(duration: 0.18), value: sidebarVisible)

            GrizzyClawStatusBar(
                store: statusBarStore,
                workFolderPath: statusBarWorkFolderPath,
                themeName: configStore.snapshot.theme
            )
        }
        .environmentObject(statusBarStore)
        .tint(AppearanceTheme.tintColor(theme: configStore.snapshot.theme) ?? Color.accentColor)
        .frame(minWidth: chromeMinWidth, minHeight: 700)
        .onReceive(NotificationCenter.default.publisher(for: .grizzyToggleMainSidebar)) { _ in
            sidebarVisible.toggle()
        }
        .onChange(of: selectedNav) { _, new in
            if new == .settings {
                openPreferencesWindow()
                selectedNav = .chat
                return
            }
            switch new {
            case .scheduler:
                DispatchQueue.main.async {
                    scheduledTasksStore.reload()
                }
            case .watchers:
                DispatchQueue.main.async {
                    workspaceStore.reload()
                    watcherStore.reload()
                }
            default:
                break
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .grizzySelectMainNav)) { note in
            if let raw = note.object as? String, let nav = SidebarNav(rawValue: raw) {
                selectedNav = nav
            }
        }
        .onKeyPress(characters: CharacterSet(charactersIn: "k"), phases: .down) { press in
            guard press.modifiers == .command else { return .ignored }
            commandPaletteVisible.toggle()
            return .handled
        }
        .overlay {
            if commandPaletteVisible {
                // Backdrop
                Color.black.opacity(0.25)
                    .ignoresSafeArea()
                    .onTapGesture { commandPaletteVisible = false }

                // Palette — vertically offset toward top
                VStack {
                    Spacer().frame(height: 80)
                    CommandPaletteView(
                        isPresented: $commandPaletteVisible,
                        items: commandPaletteItems
                    )
                    Spacer()
                }
                .transition(.opacity.combined(with: .scale(scale: 0.95)))
            }
        }
        .animation(.easeOut(duration: 0.15), value: commandPaletteVisible)
    }

    private var commandPaletteItems: [CommandPaletteItem] {
        CommandPaletteItemBuilder.allItems(
            navAction: { nav in
                if nav == .settings {
                    openPreferencesWindow()
                } else {
                    selectedNav = nav
                }
            },
            slashAction: { cmd in
                selectedNav = .chat
                NotificationCenter.default.post(name: .grizzyExecuteSlashCommand, object: cmd)
            },
            workspaces: workspaceStore.index?.workspaces ?? [],
            activeWorkspaceId: selectedWorkspaceId ?? workspaceStore.index?.activeWorkspaceId,
            switchWorkspace: { ws in
                selectedWorkspaceId = ws.id
                workspaceStore.persistActiveWorkspace(id: ws.id)
                selectedNav = .chat
            },
            toggleSidebar: {
                sidebarVisible.toggle()
            },
            newChat: {
                selectedNav = .chat
                NotificationCenter.default.post(name: .grizzyExecuteSlashCommand, object: "/new")
            },
            openPreferences: openPreferencesWindow
        )
    }

    private var chromeMinWidth: CGFloat {
        var w: CGFloat = 720
        if sidebarVisible { w += 240 }
        return w
    }

    /// Plain split columns — not `.inspector()`. On macOS 27, inspector hosting + List/NavigationSplitView
    /// crashes in `_postWindowNeedsUpdateConstraints`. More destinations use the main column full-width.
    @ViewBuilder
    private var chromeSplit: some View {
        HSplitView {
            if sidebarVisible {
                GrizzyClawSidebarChrome(
                    selectedNav: $selectedNav,
                    workspaceStore: workspaceStore,
                    selectedWorkspaceId: $selectedWorkspaceId,
                    themeName: configStore.snapshot.theme
                )
            }
            mainDetailColumn
        }
    }

    @ViewBuilder
    private var mainDetailColumn: some View {
        Group {
            if selectedNav.replacesMainContent {
                toolMainContent
            } else {
                ChatPane(
                    session: chatSession,
                    workspaceStore: workspaceStore,
                    configStore: configStore,
                    guiChatPrefs: guiChatPrefs,
                    canvasModel: visualCanvas,
                    statusBarStore: statusBarStore,
                    canvasPanelVisible: $visualCanvasWindowOpen,
                    selectedWorkspaceId: selectedWorkspaceId
                )
            }
        }
        .frame(minWidth: 600, minHeight: 480)
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button {
                    sidebarVisible.toggle()
                } label: {
                    Image(systemName: sidebarVisible ? "sidebar.left" : "sidebar.right")
                }
                .help(sidebarVisible ? "Hide sidebar (⌃⌘S)" : "Show sidebar (⌃⌘S)")
            }
            if selectedNav.replacesMainContent {
                ToolbarItem(placement: .automatic) {
                    Button("Chat") {
                        selectedNav = .chat
                    }
                    .help("Return to chat")
                }
            }
        }
    }

    @ViewBuilder
    private var toolMainContent: some View {
        switch selectedNav {
        case .chat, .settings:
            EmptyView()
        case .workspaces:
            WorkspacesMainView(
                workspaceStore: workspaceStore,
                configStore: configStore,
                chatSession: chatSession,
                selectedWorkspaceId: $selectedWorkspaceId
            )
        case .memory:
            MemoryMainView(
                workspaceStore: workspaceStore,
                selectedWorkspaceId: selectedWorkspaceId,
                theme: configStore.snapshot.theme
            )
            .id("\(selectedWorkspaceId ?? "")-\(configStore.snapshot.theme)")
        case .scheduler:
            SchedulerMainView(
                scheduledTasksStore: scheduledTasksStore,
                workspaceStore: workspaceStore,
                configStore: configStore,
                theme: configStore.snapshot.theme,
                openPreferencesWindow: openPreferencesWindow
            )
            .id(configStore.snapshot.theme)
        case .browser:
            BrowserMainView(theme: configStore.snapshot.theme)
                .id(configStore.snapshot.theme)
        case .sessions:
            SessionsMainView(configStore: configStore)
        case .swarm:
            SwarmActivityMainView()
        case .agentFlowBuilder:
            AgentFlowBuilderView(
                workspaceStore: workspaceStore,
                configStore: configStore,
                guiChatPrefs: guiChatPrefs
            )
        case .subagents:
            SubagentsMainView(configStore: configStore)
        case .conversationHistory:
            ConversationHistoryMainView(
                chatSession: chatSession,
                configStore: configStore,
                selectedWorkspaceId: $selectedWorkspaceId
            )
        case .usage:
            UsageDashboardMainView(
                workspaceStore: workspaceStore,
                configStore: configStore,
                chatSession: chatSession,
                selectedWorkspaceId: $selectedWorkspaceId
            )
        case .watchers:
            WatchersMainView(store: watcherStore, workspaceStore: workspaceStore)
        case .localModels:
            LocalModelsMainView(configStore: configStore, workspaceStore: workspaceStore)
        case .documentIndex:
            DocumentIndexMainView(
                workspaceStore: workspaceStore,
                selectedWorkspaceId: selectedWorkspaceId,
                theme: configStore.snapshot.theme
            )
            .id("\(selectedWorkspaceId ?? "")-\(configStore.snapshot.theme)")
        }
    }
}
