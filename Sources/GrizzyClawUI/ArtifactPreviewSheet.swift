import AppKit
import Foundation
import GrizzyClawAgent
import SwiftUI
import WebKit

struct ArtifactChipRow: View {
    let artifacts: [ChatArtifact]
    @Binding var preview: ChatArtifact?

    var body: some View {
        FlowWrap(spacing: 6) {
            ForEach(artifacts) { artifact in
                Button {
                    preview = artifact
                } label: {
                    Label(artifact.title, systemImage: iconName(for: artifact.kind))
                        .font(.caption)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.secondary.opacity(0.14), in: Capsule())
                }
                .buttonStyle(.plain)
                .help(artifact.suggestedFileName)
            }
        }
        .frame(maxWidth: 600, alignment: .leading)
    }

    private func iconName(for kind: ChatArtifact.Kind) -> String {
        switch kind {
        case .code: return "chevron.left.forwardslash.chevron.right"
        case .markdown: return "doc.richtext"
        case .html: return "globe"
        case .a2ui: return "rectangle.3.group"
        case .file: return "doc"
        case .text: return "doc.plaintext"
        }
    }
}

struct ArtifactPreviewSheet: View {
    let artifact: ChatArtifact
    var onA2UIAction: ((String) -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(artifact.title)
                        .font(.headline)
                    Text(artifact.suggestedFileName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Download") { saveToDisk() }
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            previewBody
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(16)
        .frame(minWidth: 520, minHeight: 380)
    }

    @ViewBuilder
    private var previewBody: some View {
        switch artifact.kind {
        case .a2ui:
            A2UICardStack(json: artifact.content, onAction: { prompt in
                onA2UIAction?(prompt)
                dismiss()
            })
                .clipShape(RoundedRectangle(cornerRadius: 8))
        case .html:
            ArtifactHTMLWebView(html: artifact.content)
                .clipShape(RoundedRectangle(cornerRadius: 8))
        case .markdown:
            ScrollView {
                Text(markdownAttributed)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
        case .code, .text, .file:
            ScrollView {
                Text(displayContent.isEmpty ? "(empty file)" : displayContent)
                    .font(.system(.body, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
        }
    }

    private var displayContent: String {
        if !artifact.content.isEmpty { return artifact.content }
        if let path = artifact.filePath {
            let expanded = (path as NSString).expandingTildeInPath
            if let data = FileManager.default.contents(atPath: expanded),
               let text = String(data: data, encoding: .utf8)
            {
                return text
            }
            return "File: \(path)"
        }
        return ""
    }

    private var markdownAttributed: AttributedString {
        if let a = try? AttributedString(markdown: displayContent) { return a }
        return AttributedString(displayContent)
    }

    private func saveToDisk() {
        let panel = NSSavePanel()
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = artifact.suggestedFileName
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                if !artifact.content.isEmpty {
                    try artifact.content.write(to: url, atomically: true, encoding: .utf8)
                } else if let path = artifact.filePath {
                    let src = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
                    if FileManager.default.fileExists(atPath: url.path) {
                        try FileManager.default.removeItem(at: url)
                    }
                    try FileManager.default.copyItem(at: src, to: url)
                } else {
                    try Data().write(to: url)
                }
            } catch {
                NSAlert(error: error).runModal()
            }
        }
    }
}

private struct ArtifactHTMLWebView: NSViewRepresentable {
    let html: String

    func makeNSView(context: Context) -> WKWebView {
        let view = WKWebView()
        view.setValue(false, forKey: "drawsBackground")
        view.loadHTMLString(html, baseURL: nil)
        return view
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {
        nsView.loadHTMLString(html, baseURL: nil)
    }
}

/// Simple wrapping layout for artifact chips without a third-party flow layout.
private struct FlowWrap<Content: View>: View {
    var spacing: CGFloat = 6
    @ViewBuilder var content: () -> Content

    var body: some View {
        _FlowWrapLayout(spacing: spacing) {
            content()
        }
    }
}

private struct _FlowWrapLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var widthUsed: CGFloat = 0
        for sub in subviews {
            let size = sub.sizeThatFits(.unspecified)
            if x + size.width > maxWidth, x > 0 {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widthUsed = max(widthUsed, x - spacing)
        }
        return CGSize(width: widthUsed, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for sub in subviews {
            let size = sub.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX, x > bounds.minX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            sub.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
