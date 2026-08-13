import Foundation
import GrizzyClawCore
import SwiftUI

/// In-app Multi-Agent tab: channel specialists, native sub-agent runs, and swarm activity.
struct MultiAgentStatusView: View {
    @ObservedObject var workspaceStore: WorkspaceStore
    var selectedWorkspaceId: String?
    var fontSnapshot: UserConfigSnapshot

    @State private var activeLines: [String] = []
    @State private var completedLines: [String] = []
    @State private var activityLines: [String] = []
    @State private var debugLine: String = ""

    private var currentWorkspace: WorkspaceRecord? {
        guard let id = selectedWorkspaceId else { return nil }
        return workspaceStore.index?.workspaces.first(where: { $0.id == id })
    }

    private var channel: String {
        SwarmSetupModels.channelNormalized(currentWorkspace?.config?.string(forKey: "inter_agent_channel") ?? "")
    }

    private var specialists: [WorkspaceRecord] {
        let ch = channel
        return (workspaceStore.index?.workspaces ?? []).filter { ws in
            guard ws.interAgentEnabled, ws.id != currentWorkspace?.id else { return false }
            let role = (ws.config?.string(forKey: "swarm_role") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !role.isEmpty, role.lowercased() != "none", role != "leader" else { return false }
            return SwarmSetupModels.channelNormalized(ws.config?.string(forKey: "inter_agent_channel") ?? "") == ch
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Multi-Agent")
                    .font(AppearanceTheme.swiftUIFont(fontSnapshot, delta: 9, weight: .semibold))
                Text(
                    "Type @mentions in Chat to hand work to specialists on this channel. "
                        + "Leader auto-delegate and spawn_subagent run natively (no Python daemon required)."
                )
                .font(AppearanceTheme.swiftUIFont(fontSnapshot, delta: 1))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

                group("Channel") {
                    LabeledContent("Inter-agent channel", value: channel)
                    LabeledContent(
                        "Auto-delegate",
                        value: (currentWorkspace?.config?.bool(forKey: "swarm_auto_delegate") == true) ? "On" : "Off"
                    )
                    LabeledContent(
                        "Consensus",
                        value: (currentWorkspace?.config?.bool(forKey: "swarm_consensus") == true) ? "On" : "Off"
                    )
                    LabeledContent(
                        "Sub-agents",
                        value: (currentWorkspace?.config?.bool(forKey: "subagents_enabled") == true) ? "Enabled" : "Disabled"
                    )
                }

                group("Specialists") {
                    if specialists.isEmpty {
                        Text("No other inter-agent workspaces on this channel. Use Swarm setup or enable @mentions on specialist workspaces.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(specialists) { ws in
                            HStack {
                                Text(ws.icon ?? "🤖")
                                Text(ws.name)
                                Spacer()
                                Text("@\(ws.mentionSlug)")
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                            }
                        }
                    }
                }

                group("Active runs") {
                    if activeLines.isEmpty {
                        Text("None").foregroundStyle(.secondary)
                    } else {
                        ForEach(Array(activeLines.enumerated()), id: \.offset) { _, line in
                            Text(line).textSelection(.enabled)
                        }
                    }
                }

                group("Recently completed") {
                    if completedLines.isEmpty {
                        Text("None").foregroundStyle(.secondary)
                    } else {
                        ForEach(Array(completedLines.prefix(8).enumerated()), id: \.offset) { _, line in
                            Text(line).textSelection(.enabled)
                        }
                    }
                }

                group("Swarm activity") {
                    if activityLines.isEmpty {
                        Text("No events yet.").foregroundStyle(.secondary)
                    } else {
                        ForEach(Array(activityLines.suffix(12).enumerated()), id: \.offset) { _, line in
                            Text(line)
                                .font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)
                        }
                    }
                }

                if !debugLine.isEmpty {
                    Text(debugLine)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(20)
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .task { await refresh() }
        .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in
            Task { await refresh() }
        }
    }

    @ViewBuilder
    private func group(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(AppearanceTheme.swiftUIFont(fontSnapshot, delta: 2, weight: .semibold))
            content()
        }
    }

    private func refresh() async {
        let state = await GrizzyClawSubagentRegistry.shared.gatewayState()
        let activity = GrizzyClawSwarmActivityStore.recentLines(limit: 40)
        await MainActor.run {
            activeLines = state.activeLines
            completedLines = state.completedLines
            debugLine = state.debugLine
            activityLines = activity
        }
    }
}
