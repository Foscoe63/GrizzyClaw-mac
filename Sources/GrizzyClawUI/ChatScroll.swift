import SwiftUI
import GrizzyClawAgent
import GrizzyClawCore

/// Scrollable chat transcript view with message bubbles.
struct ChatScroll: View {
    let session: ChatSessionModel
    let guiChatPrefs: GuiChatPrefsStore
    let configStore: ConfigStore
    let workspaceStore: WorkspaceStore
    let workspaceDisplayName: String
    let selectedWorkspaceId: String?
    let snap: UserConfigSnapshot
    let colorScheme: ColorScheme
    let comfortableMargins: Bool
    let emptyStateWelcome: String
    let onSend: (String) -> Void
    let onEdit: (ChatMessage) -> Void
    let onRegenerate: (ChatMessage) -> Void
    let onBranch: (ChatMessage) -> Void
    let onRunCodeBlock: (String, String) -> Void
    let onSpeak: (String) -> Void
    let onFeedbackUp: () -> Void
    let onFeedbackDown: () -> Void
    
    var body: some View {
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
                        let speakAction: ((String) -> Void)? = msg.role == .assistant ? { onSpeak($0) } : nil
                        let feedbackUpAction: (() -> Void)? = msg.role == .assistant ? { onFeedbackUp() } : nil
                        let feedbackDownAction: (() -> Void)? = msg.role == .assistant ? { onFeedbackDown() } : nil
                        let editAction: ((ChatMessage) -> Void)? = msg.role == .user ? { _ in onEdit(msg) } : nil
                        let regenerateAction: ((ChatMessage) -> Void)? = msg.role == .assistant ? { _ in onRegenerate(msg) } : nil
                        let branchAction: ((ChatMessage) -> Void)? = (msg.role == .user || msg.role == .assistant) ? { _ in onBranch(msg) } : nil
                        let runCodeAction: (((String, String)) -> Void)? = msg.role == .assistant ? { pair in onRunCodeBlock(pair.0, pair.1) } : nil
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
                            onA2UIAction: { prompt in onSend(prompt) }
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
    
    private func displayText(for msg: ChatMessage) -> String {
        if !msg.content.isEmpty {
            return msg.content
        }
        if let reasoning = msg.reasoningContent, !reasoning.isEmpty {
            return reasoning
        }
        return msg.role == .assistant ? "…" : ""
    }
    
    private var workspaceAvatarResolvedPath: String? {
        guard let id = selectedWorkspaceId,
              let ws = workspaceStore.index?.workspaces.first(where: { $0.id == id })
        else { return nil }
        return ws.avatarPath
    }
}

private enum ChatScrollAnchor {
    static let bottom = "chat_transcript_bottom"
}