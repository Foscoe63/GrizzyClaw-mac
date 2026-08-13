import AppKit
import Foundation
import GrizzyClawAgent
import GrizzyClawCore
import SwiftUI

// MARK: - Python `MessageBubble` parity (main_window.py)

/// Plain 28×28 icon row control: transparent, hover wash (matches Qt stylesheet).
private struct BubbleIconButton: View {
    let help: String
    let emoji: String
    var fontSnapshot: UserConfigSnapshot
    var isDark: Bool
    let action: () -> Void

    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Text(emoji)
                .font(AppearanceTheme.swiftUIFont(fontSnapshot, delta: 0))
        }
        .buttonStyle(.plain)
        .help(help)
        .frame(width: 28, height: 28)
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(hover ? (isDark ? Color.white.opacity(0.12) : Color.black.opacity(0.1)) : Color.clear)
        )
        .onHover { hover = $0 }
        .accessibilityLabel(Text(help))
    }
}

/// Copy with ✓ flash and green tint (Python `_flash_copy_feedback`).
private struct MessageBubbleCopyButton: View {
    let text: String
    var fontSnapshot: UserConfigSnapshot
    var isDark: Bool

    @State private var copied = false
    @State private var hoverBg = false

    private var copyFill: Color {
        if copied {
            return Color(red: 0.2, green: 0.78, blue: 0.35).opacity(0.28)
        }
        if hoverBg {
            return isDark ? Color.white.opacity(0.12) : Color.black.opacity(0.1)
        }
        return Color.clear
    }

    var body: some View {
        Button {
            let p = NSPasteboard.general
            p.clearContents()
            p.setString(text, forType: .string)
            copied = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
                copied = false
            }
        } label: {
            Text(copied ? "✓" : "📋")
                .font(AppearanceTheme.swiftUIFont(fontSnapshot, delta: 0))
                .fontWeight(copied ? .semibold : .regular)
                .foregroundStyle(copied ? Color(red: 0.14, green: 0.54, blue: 0.24) : .primary)
        }
        .buttonStyle(.plain)
        .help("Copy message")
        .frame(width: 28, height: 28)
        .background(RoundedRectangle(cornerRadius: 14).fill(copyFill))
        .onHover { h in
            if !copied { hoverBg = h }
        }
    }
}

/// Parity with Python `MessageBubble`: sender label, rounded bubble, copy; user: stretch → copy → label (bottom aligned).
/// Assistant: optional avatar → label → copy → speak → 👍 → 👎 → stretch.
struct MessageBubbleView: View {
    let message: ChatMessage
    let workspaceTitle: String
    let displayText: String
    let isStreamingPlaceholder: Bool
    let colorScheme: ColorScheme
    var fontSnapshot: UserConfigSnapshot
    /// Resolved filesystem path when `~` expanded; file must exist (Python `Path(avatar_path).exists()`).
    var assistantAvatarPath: String? = nil
    var onSpeak: ((String) -> Void)? = nil
    var onFeedbackUp: (() -> Void)? = nil
    var onFeedbackDown: (() -> Void)? = nil
    /// Optional callbacks for edit, regenerate, and branch actions.
    var onEdit: (() -> Void)? = nil
    var onRegenerate: (() -> Void)? = nil
    var onBranch: (() -> Void)? = nil
    /// Run a fenced code block inline (assistant messages only).
    var onRunCodeBlock: ((String, String) -> Void)? = nil
    /// A2UI button/form submit → send a follow-up user message.
    var onA2UIAction: ((String) -> Void)? = nil

    @State private var previewArtifact: ChatArtifact?

    private var isUser: Bool { message.role == .user }
    private var isTool: Bool { message.role == .tool }

    /// Same monospace + soft-green panel as tool output — applies to assistant replies too.
    private var useTranscriptPanelStyle: Bool {
        !isUser && (message.role == .assistant || message.role == .tool)
    }

    private var sender: String {
        switch message.role {
        case .user: return "You"
        case .assistant: return workspaceTitle
        case .system: return "System"
        case .tool: return "Tool"
        }
    }

    private var isDark: Bool { colorScheme == .dark }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            if isUser { Spacer(minLength: 0) }

            VStack(alignment: isUser ? .trailing : .leading, spacing: 2) {
                Text(sender)
                    .font(AppearanceTheme.swiftUIFont(fontSnapshot, delta: -2, weight: .medium))
                    .foregroundColor(
                        AppearanceTheme.messageSenderLabelColor(
                            theme: fontSnapshot.theme,
                            transcriptPanel: useTranscriptPanelStyle,
                            isDark: isDark
                        )
                    )
                    .multilineTextAlignment(isUser ? .trailing : .leading)

                messageToolbarRow
                if let reasoning = message.reasoningContent?
                    .trimmingCharacters(in: .whitespacesAndNewlines),
                   !reasoning.isEmpty, !isUser, !isTool
                {
                    DisclosureGroup("Thinking") {
                        Text(reasoning)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .frame(maxWidth: 600, alignment: .leading)
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: 600, alignment: .leading)
                }
                if !message.artifacts.isEmpty, !isUser {
                    ArtifactChipRow(artifacts: message.artifacts, preview: $previewArtifact)
                }
                if let telemetry = message.telemetry, !isUser, !isTool {
                    telemetryCaption(telemetry)
                }
            }
            .frame(maxWidth: 750, alignment: isUser ? .trailing : .leading)
            .sheet(item: $previewArtifact) { artifact in
                ArtifactPreviewSheet(artifact: artifact, onA2UIAction: onA2UIAction)
            }

            if !isUser { Spacer(minLength: 0) }
        }
        .padding(.vertical, 4)
    }

    /// Python `row.setSpacing(8)`, copy/controls `AlignBottom` with the label.
    private var messageToolbarRow: some View {
        HStack(alignment: .bottom, spacing: 8) {
            if isUser {
                Spacer(minLength: 0)
                MessageBubbleCopyButton(text: displayText, fontSnapshot: fontSnapshot, isDark: isDark)
                if let onEdit = onEdit {
                    BubbleIconButton(help: "Edit message", emoji: "✏️", fontSnapshot: fontSnapshot, isDark: isDark) {
                        onEdit()
                    }
                }
                if let onBranch {
                    BubbleIconButton(help: "Branch conversation from here", emoji: "🔀", fontSnapshot: fontSnapshot, isDark: isDark) {
                        onBranch()
                    }
                }
                bubbleChrome
            } else {
                if let path = assistantAvatarPath,
                   FileManager.default.fileExists(atPath: path),
                   let img = NSImage(contentsOfFile: path)
                {
                    Image(nsImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 32, height: 32)
                        .clipShape(Circle())
                }
                bubbleChrome
                MessageBubbleCopyButton(text: displayText, fontSnapshot: fontSnapshot, isDark: isDark)
                if let speak = onSpeak {
                    BubbleIconButton(help: "Speak response", emoji: "🔊", fontSnapshot: fontSnapshot, isDark: isDark) {
                        speak(displayText)
                    }
                }
                if let regen = onRegenerate {
                    BubbleIconButton(help: "Regenerate response", emoji: "🔄", fontSnapshot: fontSnapshot, isDark: isDark) {
                        regen()
                    }
                }
                if let onBranch {
                    BubbleIconButton(help: "Branch conversation from here", emoji: "🔀", fontSnapshot: fontSnapshot, isDark: isDark) {
                        onBranch()
                    }
                }
                if let up = onFeedbackUp {
                    BubbleIconButton(help: "Good response", emoji: "👍", fontSnapshot: fontSnapshot, isDark: isDark, action: up)
                }
                if let down = onFeedbackDown {
                    BubbleIconButton(help: "Poor response", emoji: "👎", fontSnapshot: fontSnapshot, isDark: isDark, action: down)
                }
                Spacer(minLength: 0)
            }
        }
    }

    /// QLabel: `setMaximumWidth(600)` — wrap within 600pt; height hugs the wrapped text.
    /// (`fixedSize(horizontal: true)` was preventing wrap and left bubbles one line tall.)
    private var bubbleChrome: some View {
        VStack(alignment: isUser ? .trailing : .leading, spacing: 8) {
            if isUser, !message.imageAttachments.isEmpty {
                userAttachmentThumbnails
            }
            bubbleTextCore
                .font(AppearanceTheme.swiftUIFont(fontSnapshot, delta: bubbleFontSizeDelta))
                .fontDesign(bubbleFontDesign)
                .foregroundColor(bubbleForeground)
                .multilineTextAlignment(isUser ? .trailing : .leading)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            bubbleBackground,
            in: UnevenRoundedRectangle(
                topLeadingRadius: 18,
                bottomLeadingRadius: isUser ? 18 : 4,
                bottomTrailingRadius: isUser ? 4 : 18,
                topTrailingRadius: 18
            )
        )
        .overlay {
            if let stroke = AppearanceTheme.userMessageBubbleStroke(theme: fontSnapshot.theme), isUser {
                UnevenRoundedRectangle(
                    topLeadingRadius: 18,
                    bottomLeadingRadius: 18,
                    bottomTrailingRadius: 4,
                    topTrailingRadius: 18
                )
                .strokeBorder(stroke, lineWidth: 1)
            }
        }
        .frame(maxWidth: 600, alignment: isUser ? .trailing : .leading)
    }

    private var userAttachmentThumbnails: some View {
        HStack(spacing: 6) {
            ForEach(message.imageAttachments, id: \.filePath) { attachment in
                let path = (attachment.filePath as NSString).expandingTildeInPath
                if let img = NSImage(contentsOfFile: path) {
                    Image(nsImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 72, height: 72)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                } else {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.secondary.opacity(0.15))
                        .frame(width: 72, height: 72)
                        .overlay(Text("🖼").font(.caption))
                }
            }
        }
    }

    private var bubbleFontSizeDelta: CGFloat {
        if isUser { return 1 }
        if isTool { return 0 }
        return useTranscriptPanelStyle ? 0 : 1
    }

    private var bubbleFontDesign: Font.Design {
        if isUser { return .default }
        if isTool { return .default }
        return useTranscriptPanelStyle ? .monospaced : .default
    }

    @ViewBuilder
    private var bubbleTextCore: some View {
        if isTool {
            Text(Self.toolMarkdownAttributed(displayText))
        } else if isUser {
            Text(isStreamingPlaceholder && displayText == "…" ? "…" : displayText)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(renderedContentParts, id: \.id) { part in
                    switch part {
                    case .text(let text, _):
                        Text(text)
                    case .codeBlock(let lang, let code, _):
                        CodeBlockRenderer(
                            language: lang,
                            code: code,
                            onRun: onRunCodeBlock.map { run in { run(lang, code) } }
                        )
                    }
                }
            }
        }
    }

    /// Parses display text into paragraphs and code blocks for rendering.
    private var renderedContentParts: [ContentPart] {
        let regex = try? NSRegularExpression(
            pattern: "```(\\w*)\\s*\\n([\\s\\S]*?)```",
            options: []
        )
        guard let regex = regex else {
            return [.text(displayText, id: textPartID(0))]
        }

        let ns = displayText as NSString
        let fullRange = NSRange(location: 0, length: ns.length)
        let matches = regex.matches(in: displayText, options: [], range: fullRange)

        guard !matches.isEmpty else {
            return [.text(displayText, id: textPartID(0))]
        }

        var parts: [ContentPart] = []
        var lastEnd = 0

        for match in matches {
            let nsRange = match.range

            // Add text before this code block
            if nsRange.location > lastEnd {
                let before = ns.substring(with: NSRange(location: lastEnd, length: nsRange.location - lastEnd))
                if !before.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    parts.append(.text(before.trimmingCharacters(in: .whitespacesAndNewlines), id: textPartID(lastEnd)))
                }
            }

            // Add code block
            let langRange = match.range(at: 1)
            let codeRange = match.range(at: 2)
            let lang = langRange.location != NSNotFound ? ns.substring(with: langRange).trimmingCharacters(in: .whitespacesAndNewlines) : ""
            let code = codeRange.location != NSNotFound ? ns.substring(with: codeRange).trimmingCharacters(in: .whitespacesAndNewlines) : ""
            parts.append(.codeBlock(lang, code, UUID()))

            lastEnd = nsRange.location + nsRange.length
        }

        // Add remaining text after last code block
        if lastEnd < ns.length {
            let remaining = ns.substring(from: lastEnd)
            if !remaining.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                parts.append(.text(remaining.trimmingCharacters(in: .whitespacesAndNewlines), id: textPartID(lastEnd)))
            }
        }

        return parts.isEmpty ? [.text(displayText, id: textPartID(0))] : parts
    }

    private func textPartID(_ offset: Int) -> UUID {
        var bytes = [UInt8](repeating: 0, count: 16)
        withUnsafeBytes(of: message.id.uuid) { src in
            for i in 0..<16 { bytes[i] = src[i] }
        }
        withUnsafeBytes(of: UInt32(offset).bigEndian) { src in
            for i in 0..<4 { bytes[12 + i] = src[i] }
        }
        return UUID(uuid: (
            bytes[0], bytes[1], bytes[2], bytes[3],
            bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11],
            bytes[12], bytes[13], bytes[14], bytes[15]
        ))
    }

    private func telemetryCaption(_ telemetry: MessageTelemetry) -> some View {
        HStack(spacing: 8) {
            if telemetry.totalTokens > 0 {
                Text("\(telemetry.totalTokens) tokens")
            } else if telemetry.promptTokens > 0 || telemetry.completionTokens > 0 {
                Text("\(telemetry.promptTokens) in · \(telemetry.completionTokens) out")
            }
            if let cost = telemetry.estimatedCostUSD, cost > 0 {
                Text(String(format: "~$%.4f", cost))
            }
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .frame(maxWidth: 600, alignment: isUser ? .trailing : .leading)
    }

    private enum ContentPart: Identifiable {
        case text(String, id: UUID)
        case codeBlock(String, String, UUID)

        var id: UUID {
            switch self {
            case .text(_, let id): return id
            case .codeBlock(_, _, let id): return id
            }
        }
    }

    /// Renders common MCP tool output (Markdown lists, **bold**, links) with plain-text fallback.
    private static func toolMarkdownAttributed(_ s: String) -> AttributedString {
        if let a = try? AttributedString(markdown: s) {
            return a
        }
        if let a = try? AttributedString(
            markdown: s,
            options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        ) {
            return a
        }
        return AttributedString(s)
    }

    private var bubbleBackground: Color {
        if isUser {
            return AppearanceTheme.userMessageBubbleBackground(theme: fontSnapshot.theme)
        }
        return AppearanceTheme.assistantMessageBubbleBackground(
            theme: fontSnapshot.theme,
            transcriptPanel: useTranscriptPanelStyle,
            isDark: isDark
        )
    }

    private var bubbleForeground: Color {
        AppearanceTheme.messageBubbleForeground(
            theme: fontSnapshot.theme,
            isUser: isUser,
            transcriptPanel: useTranscriptPanelStyle,
            isDark: isDark
        )
    }
}

