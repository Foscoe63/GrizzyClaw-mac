import SwiftUI

/// Renders a fenced code block with syntax highlighting, copy button, and optional run action.
struct CodeBlockRenderer: View {
    let language: String
    let code: String
    var onRun: (() -> Void)? = nil

    @State private var copied = false
    @State private var hoverBg = false

    private var highlightedText: AttributedString {
        if let attributed = try? AttributedString(
            markdown: code,
            options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        ) {
            return attributed
        }
        return AttributedString(code)
    }

    private var copyFill: Color {
        if copied {
            return Color(red: 0.2, green: 0.78, blue: 0.35).opacity(0.28)
        }
        if hoverBg {
            return Color.white.opacity(0.12)
        }
        return Color.clear
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header bar with language and actions
            HStack {
                Text(language.isEmpty ? "code" : language)
                    .font(.caption.monospaced())
                    .foregroundStyle(Color.white.opacity(0.7))
                Spacer()

                Button {
                    let p = NSPasteboard.general
                    p.clearContents()
                    p.setString(code, forType: .string)
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
                        copied = false
                    }
                } label: {
                    Text(copied ? "✓" : "📋")
                        .font(.caption)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.white.opacity(0.7))
                .help("Copy code")

                if let onRun = onRun {
                    Button {
                        onRun()
                    } label: {
                        Text("▶")
                            .font(.caption)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.white.opacity(0.7))
                    .help("Run code")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color.black.opacity(0.4))

            // Code content
            ScrollView(.horizontal) {
                Text(highlightedText)
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundStyle(Color.white.opacity(0.9))
                    .padding(12)
            }
            .background(Color.black.opacity(0.3))
        }
        .background(Color(red: 0.1, green: 0.1, blue: 0.12))
        .cornerRadius(8)
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.white.opacity(0.1), lineWidth: 1)
        )
    }
}
