import AppKit
import SwiftUI
import GrizzyClawAgent
import GrizzyClawCore

/// Multi-agent collaboration pane showing agent swarm and orchestration.
struct MultiAgentPane: View {
    let session: ChatSessionModel
    let workspaceStore: WorkspaceStore
    let configStore: ConfigStore
    let selectedWorkspaceId: String?
    let snap: UserConfigSnapshot
    let colorScheme: ColorScheme
    let onSend: (String) -> Void
    
    @State private var selectedAgentId: String? = nil
    @State private var agentDraft: String = ""
    @State private var showAgentPicker: Bool = false
    
    var body: some View {
        VStack(spacing: 0) {
            // Agent toolbar
            HStack(spacing: 12) {
                        Text("Agent Swarm")
                            .font(AppearanceTheme.swiftUIFont(snap, delta: 4, weight: .semibold))
                            .foregroundStyle(primaryLabel)
                        
                        Spacer()
                        
                        // Add agent button
                        Button(action: { showAgentPicker = true }) {
                            Image(systemName: "plus.circle.fill")
                                .font(.system(size: 20))
                                .foregroundStyle(Color(red: 0, green: 0.48, blue: 1))
                        }
                        .buttonStyle(.plain)
                        .help("Add agent to swarm")
                        .accessibilityLabel(Text("Add agent to swarm"))
                        
                        // Orchestration controls
                        HStack(spacing: 8) {
                            Button("Run All") {
                                runAllAgents()
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(session.isStreaming)
                            .accessibilityLabel(Text("Run all agents"))
                            .help("Run all agents")
                            
                            Button("Stop") {
                                session.stopStreaming()
                            }
                            .buttonStyle(.bordered)
                            .disabled(!session.isStreaming)
                            .accessibilityLabel(Text("Stop all agents"))
                            .help("Stop all agents")
                        }
                    }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(
                Rectangle()
                    .fill(Color(red: 0.95, green: 0.95, blue: 0.97))
            )
            
            Divider()
            
            // Agent list / swarm view
            ScrollView {
                LazyVStack(spacing: 12) {
                    if session.activeAgents.isEmpty {
                        EmptySwarmView(onAddAgent: { showAgentPicker = true })
                    } else {
                        ForEach(session.activeAgents) { agent in
                            AgentCardView(
                                agent: agent,
                                isSelected: selectedAgentId == agent.id,
                                onSelect: { selectedAgentId = agent.id },
                                onRemove: { removeAgent(agent) },
                                onStop: { session.stopAgent(agentId: agent.id) },
                                onSend: { prompt in
                                    sendToAgent(agent, prompt: prompt)
                                }
                            )
                        }
                    }
                }
                .padding(16)
            }
            
            Divider()
            
            // Selected agent input
            if let agentId = selectedAgentId,
               let agent = session.activeAgents.first(where: { $0.id == agentId }) {
                AgentInputArea(
                    agent: agent,
                    draft: $agentDraft,
                    onSend: { prompt in
                        sendToAgent(agent, prompt: prompt)
                        agentDraft = ""
                    }
                )
                .padding(16)
            }
        }
        .sheet(isPresented: $showAgentPicker) {
            AgentPickerSheet(
                availableAgents: availableAgents,
                onSelect: { agentConfig in
                    addAgent(agentConfig)
                    showAgentPicker = false
                }
            )
        }
    }
    
    private var primaryLabel: Color {
        AppearanceTheme.primaryText(theme: snap.theme, colorScheme: colorScheme)
    }
    
    private var availableAgents: [WorkspaceRecord] {
        workspaceStore.index?.workspaces.filter { ws in
            !session.activeAgents.contains { $0.workspaceId == ws.id }
        } ?? []
    }
    
    private func addAgent(_ workspace: WorkspaceRecord) {
        session.addAgent(
            workspaceId: workspace.id,
            config: configStore.snapshot,
            workspaceStore: workspaceStore
        )
    }
    
    private func removeAgent(_ agent: ActiveAgent) {
        session.removeAgent(agentId: agent.id)
    }
    
    private func sendToAgent(_ agent: ActiveAgent, prompt: String) {
        session.sendToAgent(
            agentId: agent.id,
            text: prompt,
            workspaceStore: workspaceStore,
            configStore: configStore,
            guiChatPrefs: session.guiChatPrefs,
            selectedWorkspaceId: selectedWorkspaceId
        )
    }
    
    private func runAllAgents() {
        for agent in session.activeAgents {
            sendToAgent(agent, prompt: agentDraft.isEmpty ? "Continue" : agentDraft)
        }
    }
}

/// Empty state for agent swarm.
private struct EmptySwarmView: View {
    let onAddAgent: () -> Void
    
    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "person.3.sequence")
                .font(.system(size: 48))
                .foregroundStyle(.secondary)
            
            Text("No agents in swarm")
                .font(.title2)
                .foregroundStyle(.secondary)
            
            Text("Add agents to collaborate on complex tasks")
                .font(.body)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
            
            Button("Add Agent", action: onAddAgent)
                .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(40)
    }
}

/// Card view for an active agent in the swarm.
private struct AgentCardView: View {
    let agent: ActiveAgent
    let isSelected: Bool
    let onSelect: () -> Void
    let onRemove: () -> Void
    let onStop: () -> Void
    let onSend: (String) -> Void
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                // Agent avatar
                if let avatar = agent.avatarPath {
                    Image(nsImage: NSImage(contentsOfFile: avatar) ?? NSImage())
                        .resizable()
                        .scaledToFill()
                        .frame(width: 32, height: 32)
                        .clipShape(Circle())
                } else {
                    Circle()
                        .fill(Color(red: 0.56, green: 0.56, blue: 0.58))
                        .frame(width: 32, height: 32)
                }
                
                VStack(alignment: .leading, spacing: 2) {
                    Text(agent.name)
                        .font(.headline)
                        .foregroundStyle(.primary)
                    
                    HStack(spacing: 8) {
                        Label(agent.model, systemImage: "cpu")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        
                        if agent.isStreaming {
                            Label("Streaming", systemImage: "waveform")
                                .font(.caption)
                                .foregroundStyle(Color(red: 0, green: 0.48, blue: 1))
                        }
                    }
                }
                
                Spacer()
                
                // Actions
                HStack(spacing: 4) {
                    if agent.isStreaming {
                        Button(action: onStop) {
                            Image(systemName: "stop.circle.fill")
                                .foregroundStyle(.red)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("Stop agent"))
                        .help("Stop streaming")
                    }

                    Button(action: onSelect) {
                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(isSelected ? Color(red: 0, green: 0.48, blue: 1) : .secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(isSelected ? "Selected" : "Select"))
                    .help(isSelected ? "Selected" : "Select")
                    
                    Button(action: onRemove) {
                        Image(systemName: "xmark.circle")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Remove agent"))
                    .help("Remove agent")
                }
            }
            
            // Agent message preview
            if let lastMessage = agent.messages.last {
                Text(lastMessage.content)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .padding(.leading, 44)
            }
            
            // Quick action buttons
            HStack(spacing: 8) {
                Button("Ask") {
                    onSend("What do you think about this?")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityLabel(Text("Ask for opinion"))
                .help("Ask for opinion")
                
                Button("Review") {
                    onSend("Please review the current state.")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityLabel(Text("Review state"))
                .help("Review state")
                
                Button("Summarize") {
                    onSend("Summarize your findings.")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityLabel(Text("Summarize findings"))
                .help("Summarize findings")
                
                Spacer()
            }
            .padding(.leading, 44)

            // Error status
            if case .error(let msg) = agent.status {
                Text(msg)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .lineLimit(2)
                    .padding(.leading, 44)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(isSelected ? Color(red: 0, green: 0.48, blue: 1).opacity(0.08) : Color(red: 0.95, green: 0.95, blue: 0.97))
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(isSelected ? Color(red: 0, green: 0.48, blue: 1) : Color.clear, lineWidth: 2)
                )
        )
        .onTapGesture { onSelect() }
    }
}

/// Input area for a specific agent.
private struct AgentInputArea: View {
    let agent: ActiveAgent
    @Binding var draft: String
    let onSend: (String) -> Void
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Message to \(agent.name)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .accessibilityLabel(Text("Message to \(agent.name)"))
            
            HStack(alignment: .bottom, spacing: 8) {
                TextEditor(text: $draft)
                    .font(.body)
                    .frame(minHeight: 36, maxHeight: 100)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 10)
                            .fill(Color(red: 0.95, green: 0.95, blue: 0.97))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(Color(red: 0.82, green: 0.82, blue: 0.84), lineWidth: 1)
                    )
                
                Button(action: { onSend(draft) }) {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 28, weight: .medium))
                        .foregroundStyle(
                            draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            ? Color(red: 0.56, green: 0.56, blue: 0.58)
                            : Color(red: 0, green: 0.48, blue: 1)
                        )
                }
                .buttonStyle(.plain)
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .keyboardShortcut(.return, modifiers: [.command])
            }
        }
    }
}

/// Sheet for picking an agent to add to the swarm.
private struct AgentPickerSheet: View {
    let availableAgents: [WorkspaceRecord]
    let onSelect: (WorkspaceRecord) -> Void
    
    @Environment(\.dismiss) private var dismiss
    
    var body: some View {
        VStack(spacing: 0) {
            Text("Add Agent to Swarm")
                .font(.headline)
                .padding()
            
            Divider()
            
            if availableAgents.isEmpty {
                Text("All available agents are already in the swarm")
                    .foregroundStyle(.secondary)
                    .padding()
            } else {
                List(availableAgents) { ws in
                    HStack(spacing: 12) {
                        if let avatar = ws.avatarPath {
                            Image(nsImage: NSImage(contentsOfFile: avatar) ?? NSImage())
                                .resizable()
                                .scaledToFill()
                                .frame(width: 32, height: 32)
                                .clipShape(Circle())
                        } else {
                            Circle()
                                .fill(Color(red: 0.56, green: 0.56, blue: 0.58))
                                .frame(width: 32, height: 32)
                        }
                        
                        VStack(alignment: .leading) {
                            Text(ws.name)
                                .font(.body)
                            Text(ws.description ?? "No description")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        
                        Spacer()
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        onSelect(ws)
                    }
                }
            }
            
            Divider()
            
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.escape)
            }
            .padding()
        }
        .frame(width: 400, height: 500)
    }
}