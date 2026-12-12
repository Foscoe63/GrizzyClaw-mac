import AppKit
import Combine
import GrizzyClawCore
import SwiftUI

// MARK: - Notification

extension Notification.Name {
    public static let grizzyToggleQuickPrompt = Notification.Name("GrizzyClaw.toggleQuickPrompt")
}

// MARK: - Panel Controller

/// Manages a floating NSPanel for quick prompt entry from any app.
@MainActor
public final class QuickPromptPanelController {
    public static let shared = QuickPromptPanelController()

    private var panel: NSPanel?
    private var previousApp: NSRunningApplication?
    private var observer: Any?

    private init() {}

    /// Wires up the toggle notification. Safe to call more than once; the previous observer is removed first.
    public func install(session: GrizzyClawSession) {
        if let observer {
            NotificationCenter.default.removeObserver(observer)
        }
        observer = NotificationCenter.default.addObserver(
            forName: .grizzyToggleQuickPrompt,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.toggle(session: session)
            }
        }
    }

    private func toggle(session: GrizzyClawSession) {
        if let panel, panel.isVisible {
            dismiss()
        } else {
            show(session: session)
        }
    }

    private func show(session: GrizzyClawSession) {
        // Capture the app the user was in before we steal focus
        previousApp = NSWorkspace.shared.frontmostApplication

        let contentView = QuickPromptView(
            session: session,
            onDismiss: { [weak self] in self?.dismiss() },
            onSendAndStay: { [weak self] in
                // After sending, keep panel open to show response
                _ = self
            },
            onSendAndDismiss: { [weak self] in
                self?.dismiss()
            }
        )

        let hostingView = NSHostingView(rootView: contentView)
        hostingView.frame = NSRect(x: 0, y: 0, width: 620, height: 160)

        let p = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 620, height: 160),
            styleMask: [.titled, .closable, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.titleVisibility = .hidden
        p.titlebarAppearsTransparent = true
        p.isMovableByWindowBackground = true
        p.level = .floating
        p.isFloatingPanel = true
        p.becomesKeyOnlyIfNeeded = false
        p.hidesOnDeactivate = false
        p.contentView = hostingView
        p.isReleasedWhenClosed = false
        p.backgroundColor = .clear
        p.isOpaque = false
        p.hasShadow = true
        p.animationBehavior = .utilityWindow

        // Center on the screen with the cursor
        if let screen = NSScreen.main {
            let screenFrame = screen.visibleFrame
            let x = screenFrame.midX - 310
            let y = screenFrame.midY + 100
            p.setFrameOrigin(NSPoint(x: x, y: y))
        }

        self.panel = p
        p.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    public func dismiss() {
        panel?.close()
        panel = nil

        // Return focus to the previous app
        if let prev = previousApp {
            prev.activate()
            previousApp = nil
        }
    }
}

// MARK: - SwiftUI View

/// Compact prompt view for the floating panel.
private struct QuickPromptView: View {
    let session: GrizzyClawSession
    let onDismiss: () -> Void
    let onSendAndStay: () -> Void
    let onSendAndDismiss: () -> Void

    @State private var promptText = ""
    @State private var responseText = ""
    @State private var isStreaming = false
    @State private var showResponse = false
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            // Prompt input row
            HStack(spacing: 10) {
                Image(systemName: "pawprint.fill")
                    .font(.title3)
                    .foregroundStyle(.secondary)

                TextField("Ask GrizzyClaw…", text: $promptText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 16))
                    .focused($isFocused)
                    .onSubmit {
                        sendPrompt(dismiss: false)
                    }
                    .accessibilityLabel(Text("Quick prompt input"))
                    .accessibilityHint(Text("Type a question and press Return to send"))

                if isStreaming {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Button {
                        sendPrompt(dismiss: false)
                    } label: {
                        Image(systemName: "paperplane.fill")
                            .font(.system(size: 14))
                    }
                    .buttonStyle(.borderless)
                    .disabled(promptText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .keyboardShortcut(.return, modifiers: [])
                    .accessibilityLabel(Text("Send prompt"))
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            if showResponse {
                Divider()

                ScrollView {
                    Text(responseText.isEmpty ? "Thinking…" : responseText)
                        .font(.system(size: 13))
                        .foregroundStyle(responseText.isEmpty ? .secondary : .primary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                }
                .frame(maxHeight: 300)

                Divider()

                HStack {
                    Text("Ctrl+Shift+Space to toggle")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                    Spacer()
                    Button("Close") { onDismiss() }
                        .buttonStyle(.borderless)
                        .font(.caption)
                        .keyboardShortcut(.escape, modifiers: [])
                    Button("Open in Chat") {
                        NotificationCenter.default.post(name: .grizzyRevealMainWindow, object: nil)
                        AppActivationPolicy.enter()
                        onDismiss()
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
            } else {
                HStack {
                    Text("Ctrl+Shift+Space to toggle  •  Return to send  •  Esc to close")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
            }
        }
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.primary.opacity(0.1), lineWidth: 0.5)
        )
        .onAppear {
            isFocused = true
        }
        .onReceive(NotificationCenter.default.publisher(for: .grizzyToggleQuickPrompt)) { _ in
            // Second press while open → dismiss
            if showResponse || !promptText.isEmpty {
                onDismiss()
            }
        }
        .onChange(of: session.chatSession.messages) { _, messages in
            guard showResponse, let last = messages.last, last.role == .assistant else { return }
            responseText = last.content
        }
        .onChange(of: session.chatSession.isStreaming) { _, streaming in
            isStreaming = streaming
        }
        .frame(width: 600)
    }

    private func sendPrompt(dismiss: Bool) {
        let text = promptText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }

        showResponse = true
        responseText = ""
        isStreaming = true

        session.chatSession.send(
            text: text,
            workspaceStore: session.workspaceStore,
            configStore: session.configStore,
            guiChatPrefs: session.guiChatPrefs,
            selectedWorkspaceId: session.selectedWorkspaceId
        )

        promptText = ""
        if dismiss { onDismiss() }
    }
}
