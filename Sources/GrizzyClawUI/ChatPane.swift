import AppKit
import Foundation
import GrizzyClawAgent
import GrizzyClawCore
import SwiftUI

enum ChatSubTab: Int {
    case chat
    case multiAgent
}

private enum ChatScrollAnchor {
    /// `ScrollViewReader` target at the end of the transcript.
    static let bottom = "chat_transcript_bottom"
}

/// Main chat UI: OpenAI-compatible SSE streaming via `ChatSessionModel`.
/// Layout aligned with Python `ChatWidget` (tabs, header, separators, rounded composer, canvas toggle).
public struct ChatPane: View {
    @ObservedObject var session: ChatSessionModel
    @ObservedObject var workspaceStore: WorkspaceStore
    @ObservedObject var configStore: ConfigStore
    @ObservedObject var guiChatPrefs: GuiChatPrefsStore
    @ObservedObject var canvasModel: VisualCanvasModel
    @ObservedObject var statusBarStore: StatusBarStore
    @Binding var canvasPanelVisible: Bool
    var selectedWorkspaceId: String?

    @State private var draft: String = ""
    @State private var showSlashPalette = false
    @State private var slashPaletteRows: [(cmd: String, label: String)] = []
    @State private var showMentionPalette = false
    @State private var mentionPaletteRows: [WorkspaceRecord] = []
    @State private var mentionReplaceRange: NSRange?
    @State private var subTab: ChatSubTab = .chat
    @State private var streamingScreenshotEmitted = false
    @State private var streamingA2UIEmitted = false
    @State private var streamingPixmapEmitted = false
    @State private var lastAssistantMessageId: UUID?
    @State private var editingMessageId: UUID? = nil
    @State private var editDraft: String = ""
    @State private var pendingImagePaths: [String] = []
    @StateObject private var speechService = SpeechService()
    @StateObject private var voiceInput = VoiceInputTranscriber()

    // PII redaction preview
    @State private var showPIIPreview = false
    @State private var piiDetections: [PIIDetection] = []
    @State private var pendingSendText = ""
    @State private var pendingSendImages: [String] = []
    @State private var piiPreviewText = ""
    @State private var piiPreviewOriginal = ""

    @Environment(\.colorScheme) private var colorScheme

    private var snap: UserConfigSnapshot { configStore.snapshot }

    public init(
        session: ChatSessionModel,
        workspaceStore: WorkspaceStore,
        configStore: ConfigStore,
        guiChatPrefs: GuiChatPrefsStore,
        canvasModel: VisualCanvasModel,
        statusBarStore: StatusBarStore,
        canvasPanelVisible: Binding<Bool>,
        selectedWorkspaceId: String?
    ) {
        self.session = session
        self.workspaceStore = workspaceStore
        self.configStore = configStore
        self.guiChatPrefs = guiChatPrefs
        self.canvasModel = canvasModel
        self.statusBarStore = statusBarStore
        self._canvasPanelVisible = canvasPanelVisible
        self.selectedWorkspaceId = selectedWorkspaceId
    }

    public var body: some View {
        VStack(spacing: 0) {
            if workspaceStore.isReloading {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            if let err = session.statusLine, !err.isEmpty {
                GrizzyClawStatusBanner(text: err)
            }
            if let info = session.infoLine, !info.isEmpty {
                GrizzyClawInfoBanner(text: info)
            }
            if !workspaceReady {
                GrizzyClawInfoBanner(
                    text: "Choose an agent in the AGENTS list at the bottom of the left sidebar. Send stays off until one is selected."
                )
            }

            headerRow
                .padding(.horizontal, comfortableMargins ? 40 : 30)
                .padding(.top, comfortableMargins ? 28 : 20)
                .padding(.bottom, 0)

            Rectangle()
                .fill(separatorColor)
                .frame(height: 1)
                .padding(.top, 16)

            Group {
                if subTab == .chat {
                    chatScroll
                } else {
                    multiAgentPane
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Rectangle()
                .fill(separatorColor)
                .frame(height: 1)
                .padding(.vertical, 16)

            ChatComposerToolbar(
                guiPrefs: guiChatPrefs,
                configStore: configStore,
                workspaceStore: workspaceStore,
                selectedWorkspaceId: selectedWorkspaceId
            )
            .padding(.horizontal, comfortableMargins ? 40 : 30)
            .padding(.bottom, 8)

            inputArea
                .padding(.horizontal, comfortableMargins ? 40 : 30)
                .padding(.bottom, 12)

            Text(
                "Visual Canvas shows screenshots, A2UI blocks, and inline images from replies. "
                    + "MCP tools run natively (including MLX ChatSession tools). Swarm @mentions and spawn_subagent run in-process."
            )
            .font(AppearanceTheme.swiftUIFont(snap, delta: -3))
            .foregroundStyle(.tertiary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, comfortableMargins ? 40 : 30)
            .padding(.bottom, 10)
        }
        .background(AppearanceTheme.chatBackground(theme: snap.theme))
        .onChange(of: session.assistantCanvasObservationEpoch) { _, _ in
            applyCanvasSyncAfterAssistantObservation()
        }
        .onChange(of: session.isStreaming) { _, streaming in
            if !streaming {
                syncCanvasFromAssistantStream(forceFinal: true)
            }
        }
        .sheet(isPresented: Binding(
            get: { editingMessageId != nil },
            set: { if !$0 { editingMessageId = nil } }
        ), content: {
            if let messageId = editingMessageId {
                editSheet(for: messageId)
            }
        })
        .sheet(isPresented: Binding(
            get: { session.pendingToolApproval != nil },
            set: { if !$0 { session.resolvePendingToolApproval(.deny(reason: "Approval dismissed.")) } }
        )) {
            if let request = session.pendingToolApproval {
                ToolApprovalSheet(request: request) { decision in
                    session.resolvePendingToolApproval(decision)
                }
            }
        }
        .sheet(isPresented: $showPIIPreview, content: {
            PIIPreviewSheet(
                detections: $piiDetections,
                previewText: $piiPreviewText,
                onConfirm: { self.sendWithRedaction() },
                onCancel: {
                    self.draft = self.piiPreviewOriginal
                    self.showPIIPreview = false
                }
            )
        })
        .onReceive(NotificationCenter.default.publisher(for: .grizzyExecuteSlashCommand)) { note in
            if let cmd = note.object as? String {
                executeSlashCommand(cmd)
            }
        }
    }

    /// Wider margins when not in compact mode (Python `layout_comfortable` vs compact).
    private var comfortableMargins: Bool {
        !configStore.snapshot.compactMode
    }

    private var separatorColor: Color {
        AppearanceTheme.separator(theme: snap.theme, colorScheme: colorScheme)
    }

    private var headerRow: some View {
        HStack(alignment: .center, spacing: 0) {
            tabPill(title: "Chat", selected: subTab == .chat) { subTab = .chat }
            tabPill(title: "Multi-Agent", selected: subTab == .multiAgent) { subTab = .multiAgent }

            Spacer(minLength: 16)

            Text(workspaceDisplayName)
                .font(AppearanceTheme.swiftUIFont(snap, delta: 11, weight: .bold))
                .foregroundStyle(primaryLabel)
                .lineLimit(1)
                .help("Active agent for this chat")

            Spacer(minLength: 16)

            Button("New Chat") {
                session.newChatArchivingPrevious(
                    selectedWorkspaceId: selectedWorkspaceId,
                    config: configStore.snapshot
                )
            }
            .buttonStyle(.link)
            .font(AppearanceTheme.swiftUIFont(snap, delta: 0))
            .disabled(session.isStreaming)
            .keyboardShortcut("n", modifiers: [.command])

            Text("|")
                .font(AppearanceTheme.swiftUIFont(snap, delta: 0))
                .foregroundStyle(Color(red: 0.82, green: 0.82, blue: 0.84))
                .padding(.horizontal, 4)

            Button("Export") {
                session.exportConversationViaPanel()
            }
            .buttonStyle(.link)
            .font(AppearanceTheme.swiftUIFont(snap, delta: 0))
            .disabled(session.isStreaming || session.messages.isEmpty)
        }
    }

    private func tabPill(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(AppearanceTheme.swiftUIFont(snap, delta: 0, weight: selected ? .bold : .regular))
                .foregroundStyle(selected ? Color(red: 0, green: 0.48, blue: 1) : Color(red: 0.56, green: 0.56, blue: 0.58))
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(selected ? Color.clear : Color.clear)
                )
        }
        .buttonStyle(.plain)
        .padding(.trailing, 4)
        .help(title)
    }

    private var primaryLabel: Color {
        AppearanceTheme.primaryText(theme: snap.theme, colorScheme: colorScheme)
    }

    private var chatScroll: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: comfortableMargins ? 12 : 8) {
                    HStack {
                        Spacer(minLength: 0)
                        Button("Clear chat") {
                            session.clearChat(
                                selectedWorkspaceId: selectedWorkspaceId,
                                config: configStore.snapshot
                            )
                        }
                        .buttonStyle(.link)
                        .font(AppearanceTheme.swiftUIFont(snap, delta: 0))
                        .disabled(session.isStreaming)
                    }
                    .padding(.bottom, 4)

                    let visible = ChatTranscriptFilter.visibleMessages(
                        session.messages,
                        mode: guiChatPrefs.mcpTranscriptMode,
                        isStreaming: session.isStreaming
                    )
                    if visible.isEmpty {
                        Text(emptyStateWelcome)
                            .font(AppearanceTheme.swiftUIFont(snap, delta: 2))
                            .foregroundStyle(Color(red: 0.56, green: 0.56, blue: 0.58))
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                            .padding(40)
                    }
                    ForEach(visible) { msg in
                        let speakAction: ((String) -> Void)? = msg.role == .assistant ? { speakAssistantReply($0) } : nil
                        let feedbackUpAction: (() -> Void)? = msg.role == .assistant ? { recordChatFeedback(up: true) } : nil
                        let feedbackDownAction: (() -> Void)? = msg.role == .assistant ? { recordChatFeedback(up: false) } : nil
                        let editAction: ((ChatMessage) -> Void)? = msg.role == .user ? { _ in startEditingMessage(msg) } : nil
                        let regenerateAction: ((ChatMessage) -> Void)? = msg.role == .assistant ? { _ in regenerateAssistantMessage(msg) } : nil
                        let branchAction: ((ChatMessage) -> Void)? = (msg.role == .user || msg.role == .assistant) ? { _ in branchFromMessage(msg) } : nil
                        let runCodeAction: (((String, String)) -> Void)? = msg.role == .assistant ? { pair in runCodeBlock(lang: pair.0, code: pair.1) } : nil
                        MessageBubbleView(
                            message: msg,
                            workspaceTitle: workspaceDisplayName,
                            displayText: displayText(for: msg),
                            isStreamingPlaceholder: streamingPlaceholder(for: msg),
                            colorScheme: colorScheme,
                            fontSnapshot: snap,
                            assistantAvatarPath: msg.role == .assistant ? workspaceAvatarResolvedPath : nil,
                            onSpeak: speakAction,
                            onFeedbackUp: feedbackUpAction,
                            onFeedbackDown: feedbackDownAction,
                            onEdit: editAction,
                            onRegenerate: regenerateAction,
                            onBranch: branchAction,
                            onRunCodeBlock: runCodeAction,
                            onA2UIAction: { prompt in sendComposerText(prompt) }
                        )
                        .frame(maxWidth: .infinity, alignment: msg.role == .user ? .trailing : .leading)
                    }
                    .id(snap.theme)
                    Color.clear
                        .frame(height: 1)
                        .id(ChatScrollAnchor.bottom)
                }
                .padding(.horizontal, comfortableMargins ? 40 : 30)
                .padding(.top, 16)
                .padding(.trailing, 12)
            }
            .onChange(of: session.assistantCanvasObservationEpoch) { _, _ in
                scrollChatToBottom(proxy: proxy)
            }
            .onChange(of: session.messages.count) { _, _ in
                scrollChatToBottom(proxy: proxy)
            }
            .onChange(of: guiChatPrefs.mcpTranscriptMode) { _, _ in
                scrollChatToBottom(proxy: proxy)
            }
        }
    }

    private func scrollChatToBottom(proxy: ScrollViewProxy) {
        DispatchQueue.main.async {
            withAnimation(.easeOut(duration: 0.2)) {
                proxy.scrollTo(ChatScrollAnchor.bottom, anchor: .bottom)
            }
        }
    }

    private func streamingPlaceholder(for msg: ChatMessage) -> Bool {
        guard msg.role == .assistant, session.isStreaming else { return false }
        return displayText(for: msg) == "…"
    }

    private var multiAgentPane: some View {
        MultiAgentStatusView(
            workspaceStore: workspaceStore,
            selectedWorkspaceId: selectedWorkspaceId,
            fontSnapshot: snap
        )
    }

    private var inputArea: some View {
        VStack(alignment: .leading, spacing: 6) {
            if showSlashPalette, !slashPaletteRows.isEmpty {
                composerPaletteScroll {
                    ForEach(slashPaletteRows, id: \.cmd) { row in
                        Button {
                            executeSlashCommand(row.cmd)
                        } label: {
                            HStack(alignment: .firstTextBaseline) {
                                Text(row.cmd)
                                    .font(AppearanceTheme.swiftUIFont(snap, delta: 0, weight: .semibold))
                                    .foregroundStyle(Color(red: 0, green: 0.48, blue: 1))
                                Text(row.label)
                                    .font(AppearanceTheme.swiftUIFont(snap, delta: 0))
                                    .foregroundStyle(primaryLabel)
                                Spacer(minLength: 0)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                        }
                        .buttonStyle(.plain)
                    }
                }
            } else if showMentionPalette, !mentionPaletteRows.isEmpty {
                composerPaletteScroll {
                    ForEach(mentionPaletteRows) { ws in
                        Button {
                            insertWorkspaceMention(ws)
                        } label: {
                            HStack(alignment: .center, spacing: 8) {
                                Text(ws.icon ?? "🤖")
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(ws.name)
                                        .font(AppearanceTheme.swiftUIFont(snap, delta: 0, weight: .medium))
                                        .foregroundStyle(primaryLabel)
                                    Text("@\(ws.mentionSlug)")
                                        .font(AppearanceTheme.swiftUIFont(snap, delta: -1))
                                        .foregroundStyle(Color(red: 0.56, green: 0.56, blue: 0.58))
                                }
                                Spacer(minLength: 0)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if !pendingImagePaths.isEmpty {
                pendingImageAttachmentRow
            }

            HStack(alignment: .bottom, spacing: 12) {
            canvasToggleButton
            attachButton
            micButton

            ZStack(alignment: .topLeading) {
                if draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text("Type your message… Type / for commands. @workspace to delegate. Shift+Enter for new line.")
                        .font(AppearanceTheme.swiftUIFont(snap, delta: 1))
                        .foregroundStyle(Color(red: 0.56, green: 0.56, blue: 0.58))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .allowsHitTesting(false)
                }
                ChatComposerNSTextView(
                    text: $draft,
                    fontSize: AppearanceTheme.baseFontSize(snap),
                    fontFamily: snap.fontFamily,
                    onSend: {
                        hideComposerPalettes()
                        send()
                    },
                    onEscape: { hideComposerPalettes() },
                    onTextOrSelectionChange: { full, range in
                        updateComposerPalettes(text: full, selectedRange: range)
                    }
                )
                .frame(minHeight: 44, maxHeight: 120)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 22)
                        .stroke(focusBorderColor, lineWidth: 1)
                        .background(RoundedRectangle(cornerRadius: 22).fill(Color(nsColor: .textBackgroundColor)))
                )
            }

            Button("Run") {
                runLastCodeBlockFromAssistant()
            }
            .font(AppearanceTheme.swiftUIFont(snap, delta: 1, weight: .medium))
            .frame(width: 56, height: 44)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(focusBorderColor, lineWidth: 1)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .controlBackgroundColor)))
            )
            .foregroundStyle(primaryLabel)
            .buttonStyle(.plain)
            .disabled(!runButtonEnabled)
            .help("Run last code block from assistant message")

            if session.isStreaming {
                Button("Stop") { session.cancel() }
                    .font(AppearanceTheme.swiftUIFont(snap, delta: 1, weight: .medium))
            }

            Button("Send") { send() }
                .font(AppearanceTheme.swiftUIFont(snap, delta: 1, weight: .medium))
                .frame(width: 80, height: 44)
                .background(
                    RoundedRectangle(cornerRadius: 22)
                        .fill(sendEnabled ? Color(red: 0, green: 0.48, blue: 1) : Color(red: 0.7, green: 0.85, blue: 1))
                )
                .foregroundStyle(.white)
                .buttonStyle(.plain)
                .disabled(!sendEnabled)
                .keyboardShortcut(.return, modifiers: [.command])
            }
        }
    }

    private func composerPaletteScroll<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: 200)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(colorScheme == .dark ? Color(red: 0.2, green: 0.2, blue: 0.22) : Color(red: 0.97, green: 0.97, blue: 0.98))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(focusBorderColor, lineWidth: 1)
        )
    }

    private func hideComposerPalettes() {
        showSlashPalette = false
        showMentionPalette = false
        mentionReplaceRange = nil
    }

    private func updateComposerPalettes(text: String, selectedRange: NSRange) {
        let ns = text as NSString
        let len = ns.length
        let cursor = min(selectedRange.location, max(0, len))
        let lineRange = ns.lineRange(for: NSRange(location: cursor, length: 0))
        let line = ns.substring(with: lineRange)
        let trimmed = line.trimmingCharacters(in: .whitespaces)

        if trimmed.hasPrefix("/") {
            showMentionPalette = false
            mentionReplaceRange = nil
            let afterSlash = String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces).lowercased()
            slashPaletteRows = ChatSlashCommands.filterCatalog(prefix: "/" + afterSlash)
            showSlashPalette = !slashPaletteRows.isEmpty
            return
        }

        showSlashPalette = false
        slashPaletteRows = []

        if let ctx = mentionContext(in: text, cursor: cursor) {
            mentionReplaceRange = ctx.replaceRange
            let currentId = selectedWorkspaceId
            let candidates = (workspaceStore.index?.workspaces ?? []).filter { ws in
                guard ws.interAgentEnabled else { return false }
                if ws.id == currentId { return false }
                let slug = ws.mentionSlug
                return ctx.filter.isEmpty
                    || slug.lowercased().contains(ctx.filter)
                    || ws.name.lowercased().contains(ctx.filter)
            }
            mentionPaletteRows = candidates
            showMentionPalette = !candidates.isEmpty
        } else {
            showMentionPalette = false
            mentionReplaceRange = nil
            mentionPaletteRows = []
        }
    }

    private struct MentionContext {
        let replaceRange: NSRange
        let filter: String
    }

    /// Active `@token` before cursor on the current line (no whitespace inside token); matches Python inter-agent slugs.
    private func mentionContext(in fullText: String, cursor: Int) -> MentionContext? {
        let ns = fullText as NSString
        let len = ns.length
        guard cursor >= 0, cursor <= len else { return nil }
        let lineRange = ns.lineRange(for: NSRange(location: cursor, length: 0))
        let lineStart = lineRange.location
        let line = ns.substring(with: lineRange) as NSString
        let posInLine = cursor - lineStart
        guard posInLine > 0 else { return nil }
        let before = line.substring(to: posInLine)
        guard let atIdx = before.lastIndex(of: "@") else { return nil }
        let atByte = before.distance(from: before.startIndex, to: atIdx)
        let afterAt = before.index(after: atIdx)
        let frag = String(before[afterAt...])
        if frag.contains(where: { $0.isWhitespace || $0.isNewline }) { return nil }
        let filter = frag.lowercased()
        let absAt = lineStart + atByte
        let replaceLen = cursor - absAt
        guard replaceLen >= 1 else { return nil }
        return MentionContext(
            replaceRange: NSRange(location: absAt, length: replaceLen),
            filter: filter
        )
    }

    private func insertWorkspaceMention(_ ws: WorkspaceRecord) {
        guard let r = mentionReplaceRange else { return }
        let ins = "@\(ws.mentionSlug) "
        let n = draft as NSString
        draft = n.replacingCharacters(in: r, with: ins)
        hideComposerPalettes()
    }

    private func executeSlashCommand(_ cmd: String) {
        draft = ""
        hideComposerPalettes()
        applySlashAction(ChatSlashCommands.resolve(cmd))
    }

    private func sendComposerText(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        session.send(
            text: trimmed,
            workspaceStore: workspaceStore,
            configStore: configStore,
            guiChatPrefs: guiChatPrefs,
            selectedWorkspaceId: selectedWorkspaceId,
            guiLlmOverride: guiChatPrefs.resolverLlmOverride()
        )
    }

    private func applySlashAction(_ action: ChatSlashAction) {
        switch action {
        case .newChat, .clear:
            session.newChatArchivingPrevious(
                selectedWorkspaceId: selectedWorkspaceId,
                config: configStore.snapshot
            )
        case .export:
            session.exportConversationViaPanel()
        case .localHelp(let text):
            session.setChatBannerInfo(text)
        case .toggleCompact:
            toggleYamlBool("compact_mode", banner: "Compact UI")
        case .toggleStrict:
            toggleYamlBool("exec_strict_mode", banner: "Strict command approval")
        case .showModel:
            session.setChatBannerInfo("Model: \(currentWorkspaceModel())")
        case .setModel(let id):
            patchWorkspaceConfig(["llm_model": .string(id)], banner: "Model set to \(id)")
        case .showProvider:
            session.setChatBannerInfo("Provider: \(currentWorkspaceProvider())")
        case .setProvider(let id):
            patchWorkspaceConfig(["llm_provider": .string(id)], banner: "Provider set to \(id)")
        case .sendMessage(let text):
            sendComposerText(text)
        case .saveMemory(let text):
            persistMemory(text)
        case .saveLastAssistant:
            guard let content = session.messages.reversed().first(where: { $0.role == .assistant })?.content
                .trimmingCharacters(in: .whitespacesAndNewlines),
                !content.isEmpty
            else {
                session.setChatBannerInfo("No assistant message to save.")
                return
            }
            persistMemory(content)
        case .showMemories:
            showStoredMemories()
        case .forgetMemory(let query):
            forgetStoredMemory(query)
        case .unknown(let cmd):
            session.setChatBannerInfo("Unknown slash command \(cmd). Type /help.")
        }
    }

    private func persistMemory(_ text: String) {
        guard let ws = currentWorkspace() else {
            session.setChatBannerInfo("Select a workspace first.")
            return
        }
        do {
            let n = try ConversationMemoryCapture.persistExplicit(
                content: text,
                userId: SessionPersistence.defaultUserId,
                workspace: ws,
                sourceSessionId: selectedWorkspaceId
            )
            if n == 0 {
                session.setChatBannerInfo("That was already saved to memory.")
            } else {
                session.setChatBannerInfo("Saved to memory. Open the Memory tab to review.")
            }
        } catch {
            session.setChatBannerInfo("Could not save memory: \(error.localizedDescription)")
        }
    }

    private func showStoredMemories() {
        guard let ws = currentWorkspace() else {
            session.setChatBannerInfo("Select a workspace first.")
            return
        }
        do {
            let lines = try ConversationMemoryCapture.recentSummaries(
                userId: SessionPersistence.defaultUserId,
                workspace: ws
            )
            if lines.isEmpty {
                session.setChatBannerInfo("No stored memories yet. Try /remember I prefer dark mode")
            } else {
                session.setChatBannerInfo(lines.map { "• \($0)" }.joined(separator: "\n"))
            }
        } catch {
            session.setChatBannerInfo("Could not load memory: \(error.localizedDescription)")
        }
    }

    private func forgetStoredMemory(_ query: String) {
        guard let ws = currentWorkspace() else {
            session.setChatBannerInfo("Select a workspace first.")
            return
        }
        do {
            let n = try ConversationMemoryCapture.forgetMatching(
                query: query,
                userId: SessionPersistence.defaultUserId,
                workspace: ws
            )
            session.setChatBannerInfo(n == 0 ? "No memories matched “\(query)”." : "Forgot \(n) memor\(n == 1 ? "y" : "ies").")
        } catch {
            session.setChatBannerInfo("Could not forget memory: \(error.localizedDescription)")
        }
    }

    private func currentWorkspace() -> WorkspaceRecord? {
        guard let id = selectedWorkspaceId else { return nil }
        return workspaceStore.index?.workspaces.first(where: { $0.id == id })
    }

    private func toggleYamlBool(_ key: String, banner: String) {
        let doc = ConfigYamlDocument()
        let next = !doc.bool(key, default: false)
        doc.set(key, value: next)
        do {
            try doc.save()
            configStore.reload()
            session.setChatBannerInfo("\(banner): \(next ? "on" : "off")")
        } catch {
            session.setChatBannerInfo(error.localizedDescription)
        }
    }

    private func currentWorkspaceModel() -> String {
        guard let id = selectedWorkspaceId,
              let ws = workspaceStore.index?.workspaces.first(where: { $0.id == id })
        else { return configStore.snapshot.defaultModel }
        return ws.config?.string(forKey: "llm_model") ?? configStore.snapshot.defaultModel
    }

    private func currentWorkspaceProvider() -> String {
        guard let id = selectedWorkspaceId,
              let ws = workspaceStore.index?.workspaces.first(where: { $0.id == id })
        else { return configStore.snapshot.defaultLlmProvider }
        return ws.config?.string(forKey: "llm_provider") ?? configStore.snapshot.defaultLlmProvider
    }

    private func patchWorkspaceConfig(_ patch: [String: JSONValue], banner: String) {
        guard let id = selectedWorkspaceId,
              let ws = workspaceStore.index?.workspaces.first(where: { $0.id == id })
        else {
            session.setChatBannerInfo("Select a workspace first.")
            return
        }
        do {
            try workspaceStore.saveWorkspaceFullEditor(
                id: id,
                name: ws.name,
                description: ws.description,
                icon: ws.icon ?? "🤖",
                color: ws.color ?? "#5B8DEF",
                avatarPath: ws.avatarPath,
                configPatch: patch
            )
            session.setChatBannerInfo(banner)
        } catch {
            session.setChatBannerInfo(error.localizedDescription)
        }
    }

    private static let allSlashCommands: [(cmd: String, label: String)] = ChatSlashCommands.catalog

    private var focusBorderColor: Color {
        Color(red: 0.82, green: 0.82, blue: 0.84)
    }

    private var sendEnabled: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !session.isStreaming
            && workspaceReady
    }

    /// Python `ChatWidget._on_run_last_code_block`: enabled when we can send; tap shows info if no fence.
    private var runButtonEnabled: Bool {
        workspaceReady && !session.isStreaming
    }

    /// First ```…``` block in the last assistant message (raw content), matching Python `re.search` on that bubble.
    private func firstCodeFenceInLastAssistantMessage() -> String? {
        guard let msg = session.messages.reversed().first(where: { $0.role == .assistant }) else { return nil }
        let text = msg.content
        guard let regex = try? NSRegularExpression(
            pattern: "```(\\w*)\\s*\\n([\\s\\S]*?)```",
            options: []
        ) else { return nil }
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)
        guard let m = regex.firstMatch(in: text, options: [], range: full) else { return nil }
        let langRange = m.range(at: 1)
        let codeRange = m.range(at: 2)
        let lang = langRange.location != NSNotFound
            ? ns.substring(with: langRange).trimmingCharacters(in: .whitespacesAndNewlines)
            : ""
        guard codeRange.location != NSNotFound else { return nil }
        let code = ns.substring(with: codeRange).trimmingCharacters(in: .whitespacesAndNewlines)
        if lang.isEmpty {
            return "```\n\(code)\n```"
        }
        return "```\(lang)\n\(code)\n```"
    }

    private func runCodeBlock(lang: String, code: String) {
        let fence: String
        if lang.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            fence = "```\n\(code)\n```"
        } else {
            fence = "```\(lang)\n\(code)\n```"
        }
        session.setChatBannerInfo(nil)
        let msg = "Please run this code and show the output:\n\n\(fence)"
        session.send(
            text: msg,
            workspaceStore: workspaceStore,
            configStore: configStore,
            guiChatPrefs: guiChatPrefs,
            selectedWorkspaceId: selectedWorkspaceId,
            guiLlmOverride: guiChatPrefs.resolverLlmOverride()
        )
    }

    private func runLastCodeBlockFromAssistant() {
        guard let block = firstCodeFenceInLastAssistantMessage() else {
            session.setChatBannerInfo("No code block found in the last assistant message.")
            return
        }
        session.setChatBannerInfo(nil)
        let msg = "Please run this code and show the output:\n\n\(block)"
        session.send(
            text: msg,
            workspaceStore: workspaceStore,
            configStore: configStore,
            guiChatPrefs: guiChatPrefs,
            selectedWorkspaceId: selectedWorkspaceId,
            guiLlmOverride: guiChatPrefs.resolverLlmOverride()
        )
    }

    private var canvasToggleButton: some View {
        Button {
            canvasPanelVisible.toggle()
        } label: {
            Text("🖼")
                .font(AppearanceTheme.swiftUIFont(snap, delta: 1))
                .frame(width: 44, height: 44)
                .background(
                    Circle()
                        .fill(canvasPanelVisible ? Color(red: 0.91, green: 0.95, blue: 1) : Color.clear)
                )
        }
        .buttonStyle(.plain)
        .foregroundStyle(canvasPanelVisible ? Color(red: 0, green: 0.48, blue: 1) : Color(red: 0.56, green: 0.56, blue: 0.58))
        .help("Show or hide the Visual Canvas panel")
    }

    private var pendingImageAttachmentRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(pendingImagePaths, id: \.self) { path in
                    ZStack(alignment: .topTrailing) {
                        if let img = NSImage(contentsOfFile: path) {
                            Image(nsImage: img)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(width: 56, height: 56)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                        } else {
                            RoundedRectangle(cornerRadius: 8)
                                .fill(Color.secondary.opacity(0.2))
                                .frame(width: 56, height: 56)
                                .overlay(Text("🖼").font(.caption))
                        }
                        Button {
                            pendingImagePaths.removeAll { $0 == path }
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .offset(x: 4, y: -4)
                    }
                }
            }
            .padding(.horizontal, 4)
        }
    }

    private var attachButton: some View {
        Button {
            let panel = NSOpenPanel()
            panel.allowedContentTypes = [.png, .jpeg, .gif, .webP]
            panel.allowsMultipleSelection = true
            panel.begin { response in
                guard response == .OK else { return }
                for url in panel.urls {
                    pendingImagePaths.append(url.path)
                    if canvasModel.appendImageFile(at: url.path), !canvasPanelVisible {
                        canvasPanelVisible = true
                    }
                }
            }
        } label: {
            Text("📎")
                .font(AppearanceTheme.swiftUIFont(snap, delta: 1))
                .frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color(red: 0.56, green: 0.56, blue: 0.58))
        .help("Attach image to message (also shown on Visual Canvas)")
    }

    private var micButton: some View {
        Button {
            voiceInput.toggleTranscription(
                onPartial: { partial in draft = partial },
                onFinal: { final in
                    draft = final
                    send()
                }
            )
        } label: {
            Text(voiceInput.state == .listening ? "⏹" : "🎤")
                .font(AppearanceTheme.swiftUIFont(snap, delta: 1))
                .frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .foregroundStyle(voiceInput.state == .listening ? Color.red : Color(red: 0.56, green: 0.56, blue: 0.58))
        .help(voiceInput.state == .listening ? "Stop voice input" : "Dictate a message")
    }

    private var workspaceReady: Bool {
        guard let wid = selectedWorkspaceId, let idx = workspaceStore.index else { return false }
        return idx.workspaces.contains(where: { $0.id == wid })
    }

    private var emptyStateWelcome: String {
        if !workspaceReady {
            return "Welcome! Start a conversation by typing a message below.\n\nSelect an agent in the left sidebar first."
        }
        return "Welcome! Start a conversation by typing a message below.\n\n"
            + "I can help with questions, remember things for you, schedule tasks, and browse the web."
    }

    /// Python `_workspace_display_name`: `f"{icon} {name}"` for assistant sender label.
    private var workspaceDisplayName: String {
        let orch = OrchestratorConfigurationStore.load().resolvedDisplayName
        guard let id = selectedWorkspaceId,
              let ws = workspaceStore.index?.workspaces.first(where: { $0.id == id })
        else {
            return orch ?? "Assistant"
        }
        let icon = (ws.icon ?? "🤖").trimmingCharacters(in: .whitespacesAndNewlines)
        let base = icon.isEmpty ? ws.name : "\(icon) \(ws.name)"
        if let orch {
            return "\(base) · \(orch)"
        }
        return base
    }

    /// Expanded path; only when file exists (Python `MessageBubble` avatar).
    private var workspaceAvatarResolvedPath: String? {
        guard let id = selectedWorkspaceId,
              let ws = workspaceStore.index?.workspaces.first(where: { $0.id == id }),
              let raw = ws.avatarPath?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty
        else { return nil }
        let expanded = (raw as NSString).expandingTildeInPath
        return FileManager.default.fileExists(atPath: expanded) ? expanded : nil
    }

    /// Python `_on_speak_requested` on macOS: `say -r 200`.
    private func speakAssistantReply(_ raw: String) {
        if speechService.isSpeaking {
            speechService.stop()
            return
        }
        let t = Self.stripForSayCommand(raw)
        guard !t.isEmpty else { return }
        speechService.speak(t)
    }

    /// Python `_connect_feedback` → `WorkspaceManager.record_feedback`.
    private func recordChatFeedback(up: Bool) {
        guard let wid = selectedWorkspaceId else { return }
        do {
            try workspaceStore.recordFeedback(workspaceId: wid, up: up)
            session.setChatBannerInfo(up ? "Thanks for your feedback!" : "Thanks for your feedback.")
        } catch {
            GrizzyClawLog.error("recordFeedback: \(error.localizedDescription)")
        }
    }

    private static func stripForSayCommand(_ s: String) -> String {
        var t = s
        if let re = try? NSRegularExpression(pattern: #"\*\*([^*]+)\*\*"#, options: []) {
            let r = NSRange(t.startIndex..., in: t)
            t = re.stringByReplacingMatches(in: t, options: [], range: r, withTemplate: "$1")
        }
        if let re = try? NSRegularExpression(pattern: #"`([^`]+)`"#, options: []) {
            let r = NSRange(t.startIndex..., in: t)
            t = re.stringByReplacingMatches(in: t, options: [], range: r, withTemplate: "$1")
        }
        t = t.replacingOccurrences(of: "\n", with: " ")
        t = t.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.count > 5000 {
            t = String(t.prefix(5000))
        }
        return t
    }

    private func startEditingMessage(_ msg: ChatMessage) {
        guard msg.role == .user else { return }
        editingMessageId = msg.id
        editDraft = msg.content
    }

    private func branchFromMessage(_ msg: ChatMessage) {
        session.branchFrom(
            messageId: msg.id,
            selectedWorkspaceId: selectedWorkspaceId,
            config: configStore.snapshot
        )
    }

    private func regenerateAssistantMessage(_ msg: ChatMessage) {
        guard let idx = session.messages.firstIndex(where: { $0.id == msg.id }) else { return }
        // Find the user message that preceded this assistant response
        var userIdx = idx - 1
        while userIdx >= 0 && session.messages[userIdx].role != .user {
            userIdx -= 1
        }
        guard userIdx >= 0 else { return }
        session.regenerate(
            fromIndex: userIdx,
            workspaceStore: workspaceStore,
            configStore: configStore,
            guiChatPrefs: guiChatPrefs,
            selectedWorkspaceId: selectedWorkspaceId
        )
    }

    private func editSheet(for messageId: UUID) -> some View {
        VStack(spacing: 12) {
            Text("Edit Message")
                .font(.headline)
            TextEditor(text: $editDraft)
                .frame(minWidth: 400, minHeight: 200)
            HStack {
                Spacer()
                Button("Cancel") { editingMessageId = nil }
                    .keyboardShortcut(.escape)
                Button("Save") {
                    guard let msg = session.messages.first(where: { $0.id == messageId }),
                          editDraft.trimmingCharacters(in: .whitespacesAndNewlines) != msg.content else {
                        editingMessageId = nil
                        return
                    }
                    session.editMessage(id: messageId, newContent: editDraft)
                    // Re-send with updated content
                    session.send(
                        text: editDraft,
                        workspaceStore: workspaceStore,
                        configStore: configStore,
                        guiChatPrefs: guiChatPrefs,
                        selectedWorkspaceId: selectedWorkspaceId,
                        guiLlmOverride: guiChatPrefs.resolverLlmOverride(),
                        isRegeneration: true
                    )
                    editingMessageId = nil
                }
                .keyboardShortcut(.return, modifiers: [.command])
            }
        }
        .padding()
    }

    private func displayText(for msg: ChatMessage) -> String {
        let raw = msg.content
        if msg.role == .assistant {
            let stripped = CanvasExtraction.stripDisplayControls(raw)
            return stripped.isEmpty && session.isStreaming ? "…" : stripped
        }
        if msg.role == .tool {
            return McpToolTranscriptFormatting.toolMessageDisplayString(rawContent: raw)
        }
        return raw
    }

    private func send() {
        let t = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty || !pendingImagePaths.isEmpty else { return }
        hideComposerPalettes()
        
        // Check for PII redaction preview before sending
        let settings = PrivacyFilterSettings(
            enabled: snap.privacyFilterEnabled,
            redactBeforeCloudSend: snap.privacyFilterRedactBeforeCloudSend,
            failClosed: snap.privacyFilterFailClosed
        )
        let detections = PrivacyFilter.detections(in: t, settings: settings)
        
        if !detections.isEmpty {
            // Show preview - keep original draft and show confirmation sheet
            piiPreviewText = t
            piiPreviewOriginal = t
            piiDetections = detections
            showPIIPreview = true
            return
        }
        
        let images = pendingImagePaths
        pendingImagePaths = []
        draft = ""
        statusBarStore.showMessage("Sending to \(snap.defaultLlmProvider)...")
        session.send(
            text: t,
            workspaceStore: workspaceStore,
            configStore: configStore,
            guiChatPrefs: guiChatPrefs,
            selectedWorkspaceId: selectedWorkspaceId,
            guiLlmOverride: guiChatPrefs.resolverLlmOverride(),
            imagePaths: images
        )
    }

    /// Uses `session.assistantCanvasObservationEpoch` (coalesced in `ChatSessionModel`) instead of `onChange(of: messages)` to avoid SwiftUI updating multiple times per frame.
    private func applyCanvasSyncAfterAssistantObservation() {
        let aid = session.messages.last(where: { $0.role == .assistant })?.id
        if aid != lastAssistantMessageId {
            lastAssistantMessageId = aid
            streamingScreenshotEmitted = false
            streamingA2UIEmitted = false
            streamingPixmapEmitted = false
        }
        syncCanvasFromAssistantStream()
    }

    private func syncCanvasFromAssistantStream(forceFinal: Bool = false) {
        guard let last = session.messages.last, last.role == .assistant else { return }
        let text = last.content
        guard !text.isEmpty || forceFinal else { return }

        if !streamingScreenshotEmitted {
            if let path = CanvasExtraction.extractScreenshotPath(text) {
                canvasModel.setAgentScreenshot(path: path)
                streamingScreenshotEmitted = true
                if !canvasPanelVisible { canvasPanelVisible = true }
            }
        }

        if !streamingA2UIEmitted, let json = CanvasExtraction.extractA2UIPayloadString(text), !json.isEmpty {
            canvasModel.appendA2UIPreview(json)
            streamingA2UIEmitted = true
            if !canvasPanelVisible { canvasPanelVisible = true }
        }

        if !streamingPixmapEmitted, let pair = CanvasExtraction.extractBase64Image(text),
           let img = NSImage(data: pair.data)
        {
            canvasModel.appendPixmap(img)
            streamingPixmapEmitted = true
            if !canvasPanelVisible { canvasPanelVisible = true }
        }
    }

    /// Sends the PII-preview-confirmed redacted text to the session.
    private func sendWithRedaction() {
        showPIIPreview = false
        guard !piiDetections.isEmpty else { return }
        let original = piiPreviewOriginal
        var redacted = original
        // Apply redactions from last to first so indices stay valid
        for detection in piiDetections.reversed() {
            redacted = redacted.replacingOccurrences(
                of: detection.originalText,
                with: "[REDACTED: " + detection.type.displayName + "]",
                options: .caseInsensitive,
                range: nil
            )
        }
        // Clear draft and send redacted text
        let images = pendingImagePaths
        draft = ""
        pendingImagePaths = []
        hideComposerPalettes()
        statusBarStore.showMessage("Sending to \(snap.defaultLlmProvider)...")
        session.send(
            text: redacted,
            workspaceStore: workspaceStore,
            configStore: configStore,
            guiChatPrefs: guiChatPrefs,
            selectedWorkspaceId: selectedWorkspaceId,
            guiLlmOverride: guiChatPrefs.resolverLlmOverride(),
            imagePaths: images
        )
    }
}

/// Sheet shown before sending when PII is detected, letting the user preview
/// what will be redacted and confirm or cancel.
struct PIIPreviewSheet: View {
    @Binding var detections: [PIIDetection]
    @Binding var previewText: String
    var onConfirm: () -> Void
    var onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Privacy Preview")
                .font(.headline)
                .frame(maxWidth: .infinity, alignment: .leading)

            Text("The following sensitive data was detected in your message. It will be redacted before sending:")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(detections) { detection in
                    HStack(alignment: .top, spacing: 8) {
                        Text(detection.type.displayName)
                            .font(.caption)
                            .fontWeight(.medium)
                            .foregroundStyle(.blue)
                            .frame(width: 110, alignment: .leading)
                        Text(detection.originalText)
                            .font(.caption)
                            .foregroundStyle(.primary)
                        Spacer(minLength: 8)
                        Text("→ [REDACTED]")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)
                                        }
                }
            }
            .frame(maxHeight: 200)

            Divider()

            HStack {
                Button("Cancel") {
                    onCancel()
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button("Send Redacted") {
                    onConfirm()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 520, height: 420)
    }
}
