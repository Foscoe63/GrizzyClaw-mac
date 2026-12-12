import AppKit
import SwiftUI
import GrizzyClawAgent
import GrizzyClawCore

/// Input area for the chat pane with composer and send button.
struct ChatInputArea: View {
    @Binding var draft: String
    @Binding var showSlashPalette: Bool
    @Binding var showAtMentionPalette: Bool
    @Binding var showEmojiPicker: Bool
    let session: ChatSessionModel
    let workspaceStore: WorkspaceStore
    let configStore: ConfigStore
    let guiChatPrefs: GuiChatPrefsStore
    let selectedWorkspaceId: String?
    let snap: UserConfigSnapshot
    let colorScheme: ColorScheme
    let comfortableMargins: Bool
    let sendEnabled: Bool
    let runButtonEnabled: Bool
    let onSend: () -> Void
    let onRunLastCodeBlock: () -> Void
    let onSlashCommand: (String) -> Void
    let onAtMention: (String) -> Void
    let onEmoji: (String) -> Void
    
    var body: some View {
        VStack(spacing: 8) {
            // Slash command palette
            if showSlashPalette {
                SlashCommandPalette(
                    onSelect: { cmd in
                        onSlashCommand(cmd)
                        showSlashPalette = false
                    },
                    onDismiss: { showSlashPalette = false }
                )
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
            
            // @mention palette
            if showAtMentionPalette {
                AtMentionPalette(
                    workspaces: workspaceStore.index?.workspaces ?? [],
                    onSelect: { wsId in
                        onAtMention(wsId)
                        showAtMentionPalette = false
                    },
                    onDismiss: { showAtMentionPalette = false }
                )
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
            
            // Emoji picker
            if showEmojiPicker {
                EmojiPicker(onSelect: { emoji in
                    onEmoji(emoji)
                    showEmojiPicker = false
                })
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
            
            // Main input row
            HStack(alignment: .bottom, spacing: 8) {
                // Text editor
                ZStack(alignment: .topLeading) {
                    if draft.isEmpty {
                        Text("Message @workspace /command")
                            .font(AppearanceTheme.swiftUIFont(snap, delta: 0))
                            .foregroundStyle(Color(red: 0.56, green: 0.56, blue: 0.58))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                    }
                    
                    TextEditor(text: $draft)
                        .font(AppearanceTheme.swiftUIFont(snap, delta: 0))
                        .frame(minHeight: 36, maxHeight: 140)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 10)
                                .fill(Color(red: 0.95, green: 0.95, blue: 0.97))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(focusBorderColor, lineWidth: 1)
                        )
                        .accessibilityLabel(Text("Chat message input"))
                        .accessibilityHint(Text("Type your message here. Press Command Return to send."))
                }
                .frame(maxWidth: .infinity)
                
                // Action buttons
                VStack(spacing: 4) {
                    Button(action: onSend) {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 28, weight: .medium))
                            .foregroundStyle(sendEnabled ? Color(red: 0, green: 0.48, blue: 1) : Color(red: 0.56, green: 0.56, blue: 0.58))
                    }
                    .buttonStyle(.plain)
                    .disabled(!sendEnabled)
                    .keyboardShortcut(.return, modifiers: [.command])
                    .help("Send (⌘↩)")
                    .accessibilityLabel(Text("Send message"))
                    .accessibilityHint(Text("Send your message to the AI assistant"))
                    
                    Button(action: onRunLastCodeBlock) {
                        Image(systemName: "play.circle.fill")
                            .font(.system(size: 22, weight: .medium))
                            .foregroundStyle(runButtonEnabled ? Color(red: 0, green: 0.48, blue: 1) : Color(red: 0.56, green: 0.56, blue: 0.58))
                    }
                    .buttonStyle(.plain)
                    .disabled(!runButtonEnabled)
                    .help("Run last code block")
                }
            }
            
            // Toolbar buttons
            HStack(spacing: 8) {
                Button(action: { showSlashPalette.toggle() }) {
                    Image(systemName: "slash.circle")
                        .font(.system(size: 16))
                }
                .buttonStyle(.borderless)
                .help("Slash commands (/)")
                
                Button(action: { showAtMentionPalette.toggle() }) {
                    Image(systemName: "at")
                        .font(.system(size: 16))
                }
                .buttonStyle(.borderless)
                .help("Mention workspace (@)")
                
                Button(action: { showEmojiPicker.toggle() }) {
                    Image(systemName: "face.smiling")
                        .font(.system(size: 16))
                }
                .buttonStyle(.borderless)
                .help("Emoji picker")
                
                Spacer()
                
                // Token counter / status
                if session.isStreaming {
                    HStack(spacing: 4) {
                        ProgressView()
                            .scaleEffect(0.6)
                        Text("Streaming…")
                            .font(AppearanceTheme.swiftUIFont(snap, delta: -2))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .animation(.easeInOut(duration: 0.15), value: showSlashPalette)
        .animation(.easeInOut(duration: 0.15), value: showAtMentionPalette)
        .animation(.easeInOut(duration: 0.15), value: showEmojiPicker)
    }
    
    private var focusBorderColor: Color {
        Color(red: 0.82, green: 0.82, blue: 0.84)
    }
}

/// Slash command palette overlay.
private struct SlashCommandPalette: View {
    let onSelect: (String) -> Void
    let onDismiss: () -> Void
    
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(ChatSlashCommands.catalog, id: \.cmd) { item in
                Button(action: { onSelect(item.cmd) }) {
                    HStack {
                        Text("/\(item.cmd)")
                            .font(.system(.body, design: .monospaced))
                            .foregroundStyle(.primary)
                        Spacer()
                        Text(item.label)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                }
                .buttonStyle(.plain)
                if item.cmd != ChatSlashCommands.catalog.last?.cmd {
                    Divider().padding(.leading, 12)
                }
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color(red: 0.95, green: 0.95, blue: 0.97))
                .shadow(radius: 4)
        )
        .frame(maxWidth: 300)
        .onAppear {
            NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                if event.keyCode == 53 { // Escape
                    onDismiss()
                    return nil
                }
                return event
            }
        }
    }
}

/// @mention palette for workspace selection.
private struct AtMentionPalette: View {
    let workspaces: [WorkspaceRecord]
    let onSelect: (String) -> Void
    let onDismiss: () -> Void
    
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(workspaces) { ws in
                Button(action: { onSelect(ws.id) }) {
                    HStack(spacing: 8) {
                        if let avatar = ws.avatarPath {
                            Image(nsImage: NSImage(contentsOfFile: avatar) ?? NSImage())
                                .resizable()
                                .scaledToFill()
                                .frame(width: 20, height: 20)
                                .clipShape(Circle())
                        } else {
                            Circle()
                                .fill(Color(red: 0.56, green: 0.56, blue: 0.58))
                                .frame(width: 20, height: 20)
                        }
                        Text(ws.name)
                            .font(.body)
                            .foregroundStyle(.primary)
                        Spacer()
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                }
                .buttonStyle(.plain)
                if ws.id != workspaces.last?.id {
                    Divider().padding(.leading, 40)
                }
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color(red: 0.95, green: 0.95, blue: 0.97))
                .shadow(radius: 4)
        )
        .frame(maxWidth: 300)
    }
}

/// Simple emoji picker.
private struct EmojiPicker: View {
    let onSelect: (String) -> Void
    
    private let emojis = ["😀", "😃", "😄", "😁", "😆", "😅", "😂", "🤣", "😊", "😇",
                          "🙂", "🙃", "😉", "😌", "😍", "🥰", "😘", "😗", "😙", "😚",
                          "😋", "😛", "😜", "🤪", "😝", "🤑", "🤗", "🤭", "🤫", "🤔"]
    
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(emojis, id: \.self) { emoji in
                    Button(action: { onSelect(emoji) }) {
                        Text(emoji)
                            .font(.title2)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color(red: 0.95, green: 0.95, blue: 0.97))
                .shadow(radius: 4)
        )
        .frame(maxWidth: 300, maxHeight: 60)
    }
}