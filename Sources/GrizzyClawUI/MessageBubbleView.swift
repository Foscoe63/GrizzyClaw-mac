import SwiftUI
import GrizzyClawAgent
import GrizzyClawCore

/// Single message bubble in the chat transcript.
struct MessageBubbleView: View {
    let message: ChatMessage
    let workspaceTitle: String
    let displayText: String
    let isStreamingPlaceholder: Bool
    let colorScheme: ColorScheme
    let fontSnapshot: UserConfigSnapshot
    let assistantAvatarPath: String?
    let onSpeak: ((String) -> Void)?
    let onFeedbackUp: (() -> Void)?
    let onFeedbackDown: (() -> Void)?
    let onEdit: ((ChatMessage) -> Void)?
    let onRegenerate: ((ChatMessage) -> Void)?
    let onBranch: ((ChatMessage) -> Void)?
    let onRunCodeBlock: (((String, String)) -> Void)?
    let onA2UIAction: ((String) -> Void)?
    
    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            if message.role == .assistant {
                AvatarView(path: assistantAvatarPath, size: 28)
                    .frame(width: 28, height: 28)
            } else {
                Spacer(minLength: 40)
            }
            
            VStack(alignment: message.role == .user ? .trailing : .leading, spacing: 4) {
                if message.role == .assistant {
                    Text(workspaceTitle)
                        .font(.caption)
                        .foregroundStyle(AppearanceTheme.messageSenderLabelColor(
                            theme: fontSnapshot.theme,
                            transcriptPanel: false,
                            isDark: colorScheme == .dark
                        ))
                        .lineLimit(1)
                        .padding(.leading, 12)
                }
                
                if isStreamingPlaceholder {
                    HStack(spacing: 4) {
                        Text("▍")
                            .font(AppearanceTheme.swiftUIFont(fontSnapshot, delta: 0))
                            .foregroundStyle(Color(red: 0.56, green: 0.56, blue: 0.58))
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(
                        RoundedRectangle(cornerRadius: 16)
                            .fill(assistantBubbleBackground)
                    )
                } else if displayText.isEmpty {
                    EmptyBubble()
                } else {
                    VStack(alignment: message.role == .user ? .trailing : .leading, spacing: 4) {
                        Text(displayText)
                            .font(AppearanceTheme.swiftUIFont(fontSnapshot, delta: 0))
                            .foregroundStyle(bubbleForeground)
                            .lineLimit(message.role == .user ? nil : nil)
                            .multilineTextAlignment(message.role == .user ? .trailing : .leading)
                            .textSelection(.enabled)
                            .onTapGesture {
                                if let onA2UIAction = onA2UIAction {
                                    onA2UIAction(displayText)
                                }
                            }
                            .overlay(
                                Group {
                                    if message.role == .assistant && displayText.contains("```") {
                                        CodeFenceOverlay(text: displayText)
                                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    } else {
                                        Color.clear
                                    }
                                }
                            )
                        
                        if message.role == .user {
                            // Copy button for user messages
                            Button(action: { copyToClipboard() }) {
                                Image(systemName: "doc.on.doc")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(Text("Copy message"))
                            .help("Copy message to clipboard")
                            .padding(.trailing, 4)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(
                        bubbleBackgroundView
                    )
                    .contextMenu {
                        if message.role == .user {
                            Button("Copy") { copyToClipboard() }
                            Divider()
                            if let onEdit = onEdit {
                                Button("Edit") { onEdit(message) }
                            }
                            if let onBranch = onBranch {
                                Button("Branch from here") { onBranch(message) }
                            }
                        } else {
                            Button("Copy") { copyToClipboard() }
                            Divider()
                            if let onSpeak = onSpeak {
                                Button("Read Aloud") { onSpeak(message.content) }
                            }
                            if let onFeedbackUp = onFeedbackUp {
                                Button("Good Response") { onFeedbackUp() }
                            }
                            if let onFeedbackDown = onFeedbackDown {
                                Button("Bad Response") { onFeedbackDown() }
                            }
                            if let onRunCodeBlock = onRunCodeBlock, extractFirstCodeBlock() != nil {
                                Button("Run Code Block") {
                                    if let (lang, code) = extractFirstCodeBlock() {
                                        onRunCodeBlock((lang, code))
                                    }
                                }
                            }
                            if let onRegenerate = onRegenerate {
                                Button("Regenerate") { onRegenerate(message) }
                            }
                            if let onBranch = onBranch {
                                Button("Branch from here") { onBranch(message) }
                            }
                        }
                    }
                }
                
                if message.role == .assistant && !isStreamingPlaceholder && !displayText.isEmpty {
                    ActionBar(
                        message: message,
                        onSpeak: onSpeak,
                        onFeedbackUp: onFeedbackUp,
                        onFeedbackDown: onFeedbackDown,
                        onRunCodeBlock: onRunCodeBlock,
                        onEdit: onEdit,
                        onRegenerate: onRegenerate,
                        onBranch: onBranch
                    )
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.horizontal, 4)
                }
            }
            .frame(maxWidth: .infinity, alignment: message.role == .user ? .trailing : .leading)
            
            if message.role == .user {
                Spacer(minLength: 40)
            }
        }
        .padding(.bottom, 4)
        .padding(.horizontal, 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(accessibilityMessageLabel))
        .accessibilityHint(message.role == .assistant ? Text("Assistant response") : Text("Your message"))
    }

    private var isDark: Bool { colorScheme == .dark }
    
    private var bubbleBackground: Color {
        if message.role == .user {
            return AppearanceTheme.userMessageBubbleBackground(theme: fontSnapshot.theme)
        } else {
            return AppearanceTheme.assistantMessageBubbleBackground(
                theme: fontSnapshot.theme,
                transcriptPanel: false,
                isDark: isDark
            )
        }
    }
    
    private var bubbleBackgroundView: some View {
        if message.role == .user {
            // User message: right-aligned, accent color bubble with tail
            return AnyView(
                RoundedRectangle(cornerRadius: 18)
                    .fill(bubbleBackground)
                    .overlay(
                        RoundedRectangle(cornerRadius: 18)
                            .stroke(bubbleStroke ?? Color.clear, lineWidth: 1)
                    )
                    .shadow(color: Color.black.opacity(isDark ? 0.2 : 0.08), radius: 4, x: 0, y: 2)
            )
        } else {
            // Assistant message: left-aligned, subtle background with tail
            return AnyView(
                RoundedRectangle(cornerRadius: 18)
                    .fill(bubbleBackground)
                    .overlay(
                        RoundedRectangle(cornerRadius: 18)
                            .stroke(Color.primary.opacity(isDark ? 0.12 : 0.08), lineWidth: 1)
                    )
                    .shadow(color: Color.black.opacity(isDark ? 0.15 : 0.05), radius: 3, x: 0, y: 1)
            )
        }
    }
    
    private var bubbleForeground: Color {
        AppearanceTheme.messageBubbleForeground(
            theme: fontSnapshot.theme,
            isUser: message.role == .user,
            transcriptPanel: false,
            isDark: isDark
        )
    }
    
    private var assistantBubbleBackground: Color {
        AppearanceTheme.assistantMessageBubbleBackground(
            theme: fontSnapshot.theme,
            transcriptPanel: false,
            isDark: isDark
        )
    }
    
    private var bubbleStroke: Color? {
        if message.role == .user {
            return AppearanceTheme.userMessageBubbleStroke(theme: fontSnapshot.theme)
        }
        return nil
    }

    private var accessibilityMessageLabel: String {
        let role = message.role == .user ? "You" : "Assistant"
        let preview = displayText.prefix(200)
        return "\(role): \(preview)"
    }
    
    private func copyToClipboard() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(message.content, forType: .string)
    }

    private func extractFirstCodeBlock() -> (String, String)? {
        let text = message.content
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
        return (lang, code)
    }
}

private struct EmptyBubble: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 12)
            .fill(Color(red: 0.95, green: 0.95, blue: 0.97))
            .frame(width: 12, height: 12)
    }
}

private struct AvatarView: View {
    let path: String?
    let size: CGFloat
    
    var body: some View {
        if let path = path {
            Image(nsImage: NSImage(contentsOfFile: path) ?? NSImage())
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(Circle())
        } else {
            Circle()
                .fill(Color(red: 0.56, green: 0.56, blue: 0.58))
                .frame(width: size, height: size)
                .overlay(
                    Image(systemName: "cpu")
                        .font(.system(size: size * 0.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.8))
                )
        }
    }
}

private struct ActionBar: View {
    let message: ChatMessage
    let onSpeak: ((String) -> Void)?
    let onFeedbackUp: (() -> Void)?
    let onFeedbackDown: (() -> Void)?
    let onRunCodeBlock: (((String, String)) -> Void)?
    let onEdit: ((ChatMessage) -> Void)?
    let onRegenerate: ((ChatMessage) -> Void)?
    let onBranch: ((ChatMessage) -> Void)?

    var body: some View {
        HStack(spacing: 8) {
            // Primary copy button - prominent
            Button(action: { copyToClipboard() }) {
                Image(systemName: "doc.on.doc.fill")
                    .font(.system(size: 14, weight: .medium))
                    .frame(width: 28, height: 28)
                    .background(Color.primary.opacity(0.08))
                    .clipShape(Circle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(Text("Copy response"))
            .help("Copy response to clipboard")

            // Secondary copy button (replaces the "round dots" menu)
            Button(action: { copyToClipboard() }) {
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 14, weight: .medium))
                    .frame(width: 28, height: 28)
                    .background(Color.primary.opacity(0.08))
                    .clipShape(Circle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(Text("Copy response"))
            .help("Copy response to clipboard")

            // Additional actions in a compact menu
            Menu {
                if let onSpeak = onSpeak {
                    Button("Read Aloud") { onSpeak(message.content) }
                }
                Divider()
                Button("Good Response") { onFeedbackUp?() }
                Button("Bad Response") { onFeedbackDown?() }
                Divider()
                if let onRunCodeBlock = onRunCodeBlock, extractFirstCodeBlock() != nil {
                    Button("Run Code Block") {
                        if let (lang, code) = extractFirstCodeBlock() {
                            onRunCodeBlock((lang, code))
                        }
                    }
                }
                if let onRegenerate = onRegenerate {
                    Button("Regenerate") { onRegenerate(message) }
                }
                if let onBranch = onBranch {
                    Button("Branch from here") { onBranch(message) }
                }
                if let onEdit = onEdit {
                    Divider()
                    Button("Edit Message") { onEdit(message) }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 14, weight: .medium))
                    .frame(width: 28, height: 28)
                    .background(Color.primary.opacity(0.08))
                    .clipShape(Circle())
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
        .padding(.vertical, 4)
        .padding(.trailing, 4)
    }

    private func copyToClipboard() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(message.content, forType: .string)
    }

    private func extractFirstCodeBlock() -> (String, String)? {
        let text = message.content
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
        return (lang, code)
    }
}

private struct CodeFenceOverlay: View {
    let text: String
    
    var body: some View {
        GeometryReader { proxy in
            Text(text)
                .font(.system(.body, design: .monospaced))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Color(red: 0.56, green: 0.56, blue: 0.58), lineWidth: 1)
                )
        }
    }
}