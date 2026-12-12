import SwiftUI
import GrizzyClawCore

/// Header row for the chat pane showing navigation tabs, workspace info, and action buttons.
struct ChatHeaderRow: View {
    @Binding var subTab: ChatSubTab
    let workspaceDisplayName: String
    let session: ChatSessionModel
    let configStore: ConfigStore
    let selectedWorkspaceId: String?
    let snap: UserConfigSnapshot
    let colorScheme: ColorScheme
    
    var body: some View {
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
    
    private var primaryLabel: Color {
        AppearanceTheme.primaryText(theme: snap.theme, colorScheme: colorScheme)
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
}