import GrizzyClawCore
import SwiftUI

// MARK: - Model

/// A node in an agent flow graph representing a workspace/agent.
struct FlowNode: Identifiable, Equatable {
    let id: String
    var workspaceId: String
    var label: String
    var position: CGPoint
    var systemPromptOverride: String?

    init(id: String = UUID().uuidString, workspaceId: String, label: String, position: CGPoint, systemPromptOverride: String? = nil) {
        self.id = id
        self.workspaceId = workspaceId
        self.label = label
        self.position = position
        self.systemPromptOverride = systemPromptOverride
    }
}

/// A directed edge between two flow nodes.
struct FlowEdge: Identifiable, Equatable {
    let id: String
    var fromNodeId: String
    var toNodeId: String
    /// Optional transform label (e.g. "summarize", "extract code").
    var label: String?

    init(id: String = UUID().uuidString, fromNodeId: String, toNodeId: String, label: String? = nil) {
        self.id = id
        self.fromNodeId = fromNodeId
        self.toNodeId = toNodeId
        self.label = label
    }
}

/// Execution status for a node during a flow run.
enum FlowNodeStatus: Equatable {
    case idle
    case running
    case completed(String) // output text
    case error(String)
}

/// Observable model for the agent flow builder canvas.
@MainActor
final class AgentFlowModel: ObservableObject {
    @Published var nodes: [FlowNode] = []
    @Published var edges: [FlowEdge] = []
    @Published var nodeStatuses: [String: FlowNodeStatus] = [:]
    @Published var isRunning = false
    @Published var selectedNodeId: String?
    @Published var connectingFromNodeId: String?

    func addNode(workspaceId: String, label: String, at position: CGPoint) {
        let node = FlowNode(workspaceId: workspaceId, label: label, position: position)
        nodes.append(node)
    }

    func removeNode(id: String) {
        nodes.removeAll { $0.id == id }
        edges.removeAll { $0.fromNodeId == id || $0.toNodeId == id }
        nodeStatuses.removeValue(forKey: id)
    }

    func addEdge(from: String, to: String, label: String? = nil) {
        guard from != to else { return }
        guard !edges.contains(where: { $0.fromNodeId == from && $0.toNodeId == to }) else { return }
        edges.append(FlowEdge(fromNodeId: from, toNodeId: to, label: label))
    }

    func removeEdge(id: String) {
        edges.removeAll { $0.id == id }
    }

    /// Returns nodes in topological order (sources first). Falls back to insertion order if cyclic.
    func topologicalOrder() -> [FlowNode] {
        var inDegree: [String: Int] = [:]
        for node in nodes { inDegree[node.id] = 0 }
        for edge in edges { inDegree[edge.toNodeId, default: 0] += 1 }
        var queue = nodes.filter { inDegree[$0.id] == 0 }
        var result: [FlowNode] = []
        while !queue.isEmpty {
            let node = queue.removeFirst()
            result.append(node)
            for edge in edges where edge.fromNodeId == node.id {
                inDegree[edge.toNodeId, default: 1] -= 1
                if inDegree[edge.toNodeId] == 0 {
                    if let next = nodes.first(where: { $0.id == edge.toNodeId }) {
                        queue.append(next)
                    }
                }
            }
        }
        // Add any remaining (cyclic) nodes
        for node in nodes where !result.contains(where: { $0.id == node.id }) {
            result.append(node)
        }
        return result
    }

    /// Runs the flow: executes nodes in topological order, passing output to downstream nodes.
    func runFlow(workspaceStore: WorkspaceStore, configStore: ConfigStore, guiChatPrefs: GuiChatPrefsStore?) {
        guard !isRunning, !nodes.isEmpty else { return }
        isRunning = true
        for node in nodes { nodeStatuses[node.id] = .idle }

        Task {
            let secrets: UserConfigSecrets
            do {
                secrets = try UserConfigLoader.loadSecretsWithKeychain()
            } catch {
                secrets = .empty
            }
            let userSnap = configStore.snapshot
            let routing = configStore.routingExtras
            let ordered = topologicalOrder()

            for node in ordered {
                guard !Task.isCancelled else { break }
                nodeStatuses[node.id] = .running

                // Gather inputs from upstream nodes
                let upstreamEdges = edges.filter { $0.toNodeId == node.id }
                var inputParts: [String] = []
                for edge in upstreamEdges {
                    if case .completed(let text) = nodeStatuses[edge.fromNodeId] {
                        let label = edge.label ?? "input"
                        inputParts.append("[\(label)] \(text)")
                    }
                }

                let prompt: String
                if inputParts.isEmpty {
                    prompt = node.systemPromptOverride ?? "You are \(node.label). Introduce yourself and describe your role."
                } else {
                    let combined = inputParts.joined(separator: "\n\n")
                    prompt = (node.systemPromptOverride ?? "Process the following inputs and respond:") + "\n\n" + combined
                }

                guard let ws = workspaceStore.index?.workspaces.first(where: { $0.id == node.workspaceId }) else {
                    nodeStatuses[node.id] = .error("Workspace \(node.workspaceId) not found")
                    continue
                }

                do {
                    let result = try await AgentTurnExecutor.runTurn(
                        sessionId: "flow_\(node.id)",
                        userId: "flow_runner",
                        userMessage: prompt,
                        userSnap: userSnap,
                        routing: routing,
                        secrets: secrets,
                        workspace: ws,
                        guiLlmOverride: guiChatPrefs?.resolverLlmOverride()
                    )
                    nodeStatuses[node.id] = .completed(result)
                } catch {
                    nodeStatuses[node.id] = .error(error.localizedDescription)
                }
            }
            isRunning = false
        }
    }

    func stopFlow() {
        isRunning = false
    }
}

// MARK: - View

/// Visual node-graph builder for designing multi-agent flows.
public struct AgentFlowBuilderView: View {
    @ObservedObject var workspaceStore: WorkspaceStore
    @ObservedObject var configStore: ConfigStore
    var guiChatPrefs: GuiChatPrefsStore?

    @StateObject private var model = AgentFlowModel()
    @State private var showAddNodeSheet = false
    @State private var canvasOffset: CGSize = .zero
    @State private var canvasScale: CGFloat = 1.0

    public init(workspaceStore: WorkspaceStore, configStore: ConfigStore, guiChatPrefs: GuiChatPrefsStore?) {
        self.workspaceStore = workspaceStore
        self.configStore = configStore
        self.guiChatPrefs = guiChatPrefs
    }

    public var body: some View {
        VStack(spacing: 0) {
            // Toolbar
            HStack(spacing: 12) {
                Text("Agent Flow Builder")
                    .font(.headline)
                Spacer()

                Button("Add Node") { showAddNodeSheet = true }
                    .buttonStyle(.bordered)
                    .disabled(model.isRunning)

                if model.isRunning {
                    ProgressView().controlSize(.small)
                    Button("Stop") { model.stopFlow() }
                        .buttonStyle(.bordered)
                        .tint(.red)
                } else {
                    Button("Run Flow") {
                        model.runFlow(
                            workspaceStore: workspaceStore,
                            configStore: configStore,
                            guiChatPrefs: guiChatPrefs
                        )
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.nodes.isEmpty)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color(nsColor: .controlBackgroundColor))

            Divider()

            // Canvas
            ZStack {
                Color(nsColor: .windowBackgroundColor)
                    .overlay(gridPattern)

                // Edges
                ForEach(model.edges) { edge in
                    if let from = model.nodes.first(where: { $0.id == edge.fromNodeId }),
                       let to = model.nodes.first(where: { $0.id == edge.toNodeId }) {
                        edgeLine(from: from.position, to: to.position, label: edge.label, edgeId: edge.id)
                    }
                }

                // Connection preview line
                if let fromId = model.connectingFromNodeId,
                   let from = model.nodes.first(where: { $0.id == fromId }) {
                    Path { path in
                        path.move(to: from.position)
                        path.addLine(to: from.position.applying(.init(translationX: 60, y: 60)))
                    }
                    .stroke(.blue.opacity(0.5), style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                }

                // Nodes
                ForEach(model.nodes) { node in
                    nodeView(node)
                        .position(node.position)
                }

                if model.nodes.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "arrow.triangle.branch")
                            .font(.system(size: 48))
                            .foregroundStyle(.secondary)
                        Text("Add agent nodes to design your flow")
                            .foregroundStyle(.secondary)
                        Text("Connect nodes to define the message pipeline")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                }
            }
            .clipped()
        }
        .sheet(isPresented: $showAddNodeSheet) {
            addNodeSheet
        }
    }

    // MARK: - Node view

    private func nodeView(_ node: FlowNode) -> some View {
        let status = model.nodeStatuses[node.id] ?? .idle
        let isSelected = model.selectedNodeId == node.id
        return VStack(spacing: 6) {
            HStack(spacing: 6) {
                Circle()
                    .fill(statusColor(status))
                    .frame(width: 10, height: 10)
                Text(node.label)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
            }

            switch status {
            case .running:
                ProgressView().controlSize(.mini)
            case .completed(let text):
                Text(String(text.prefix(80)))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            case .error(let msg):
                Text(msg)
                    .font(.caption2)
                    .foregroundStyle(.red)
                    .lineLimit(2)
            case .idle:
                EmptyView()
            }

            // Action buttons
            HStack(spacing: 4) {
                Button {
                    if model.connectingFromNodeId == nil {
                        model.connectingFromNodeId = node.id
                    } else if let fromId = model.connectingFromNodeId, fromId != node.id {
                        model.addEdge(from: fromId, to: node.id)
                        model.connectingFromNodeId = nil
                    }
                } label: {
                    Image(systemName: model.connectingFromNodeId == node.id ? "link.circle.fill" : "link")
                        .font(.caption)
                }
                .buttonStyle(.borderless)
                .help(model.connectingFromNodeId == nil ? "Connect from this node" : "Connect to this node")

                Button { model.removeNode(id: node.id) } label: {
                    Image(systemName: "trash")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
                .buttonStyle(.borderless)
                .disabled(model.isRunning)
            }
        }
        .padding(10)
        .frame(minWidth: 140)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color(nsColor: .controlBackgroundColor))
                .shadow(color: isSelected ? .blue.opacity(0.4) : .black.opacity(0.1), radius: isSelected ? 4 : 2)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(isSelected ? Color.blue : Color(nsColor: .separatorColor), lineWidth: isSelected ? 2 : 0.5)
        )
        .onTapGesture { model.selectedNodeId = node.id }
        .gesture(
            DragGesture()
                .onChanged { value in
                    if let idx = model.nodes.firstIndex(where: { $0.id == node.id }) {
                        model.nodes[idx].position = value.location
                    }
                }
        )
        .accessibilityLabel(Text("Agent node: \(node.label)"))
        .accessibilityHint(Text("Drag to reposition. Tap to select."))
    }

    // MARK: - Edge drawing

    private func edgeLine(from: CGPoint, to: CGPoint, label: String?, edgeId: String) -> some View {
        ZStack {
            Path { path in
                path.move(to: from)
                path.addLine(to: to)
            }
            .stroke(Color.blue.opacity(0.6), lineWidth: 2)

            // Arrow head
            let angle = atan2(to.y - from.y, to.x - from.x)
            let arrowLen: CGFloat = 10
            let midX = (from.x + to.x) / 2
            let midY = (from.y + to.y) / 2
            Path { path in
                let tip = CGPoint(x: midX + arrowLen * cos(angle), y: midY + arrowLen * sin(angle))
                path.move(to: tip)
                path.addLine(to: CGPoint(x: tip.x - arrowLen * cos(angle - .pi / 6), y: tip.y - arrowLen * sin(angle - .pi / 6)))
                path.move(to: tip)
                path.addLine(to: CGPoint(x: tip.x - arrowLen * cos(angle + .pi / 6), y: tip.y - arrowLen * sin(angle + .pi / 6)))
            }
            .stroke(Color.blue.opacity(0.6), lineWidth: 2)

            // Label
            if let label, !label.isEmpty {
                Text(label)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .padding(2)
                    .background(Color(nsColor: .windowBackgroundColor).opacity(0.8))
                    .position(x: midX, y: midY - 10)
            }

            // Delete button at midpoint
            Button {
                model.removeEdge(id: edgeId)
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.caption2)
                    .foregroundStyle(.red.opacity(0.7))
            }
            .buttonStyle(.plain)
            .position(x: midX, y: midY + 10)
        }
    }

    // MARK: - Grid pattern

    private var gridPattern: some View {
        Canvas { context, size in
            let spacing: CGFloat = 40
            for x in stride(from: CGFloat(0), through: size.width, by: spacing) {
                var path = Path()
                path.move(to: CGPoint(x: x, y: 0))
                path.addLine(to: CGPoint(x: x, y: size.height))
                context.stroke(path, with: .color(.gray.opacity(0.1)), lineWidth: 0.5)
            }
            for y in stride(from: CGFloat(0), through: size.height, by: spacing) {
                var path = Path()
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: size.width, y: y))
                context.stroke(path, with: .color(.gray.opacity(0.1)), lineWidth: 0.5)
            }
        }
    }

    // MARK: - Add node sheet

    private var addNodeSheet: some View {
        VStack(spacing: 0) {
            Text("Add Agent Node")
                .font(.headline)
                .padding()

            Divider()

            let workspaces = workspaceStore.index?.workspaces ?? []
            if workspaces.isEmpty {
                Text("No workspaces available")
                    .foregroundStyle(.secondary)
                    .padding()
            } else {
                List(workspaces) { ws in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(ws.name).font(.body)
                            Text(ws.description ?? ws.id)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        let offset = CGFloat(model.nodes.count) * 30
                        model.addNode(
                            workspaceId: ws.id,
                            label: ws.name,
                            at: CGPoint(x: 200 + offset, y: 200 + offset)
                        )
                        showAddNodeSheet = false
                    }
                }
            }

            Divider()

            HStack {
                Spacer()
                Button("Cancel") { showAddNodeSheet = false }
                    .keyboardShortcut(.escape)
            }
            .padding()
        }
        .frame(width: 380, height: 450)
    }

    // MARK: - Helpers

    private func statusColor(_ status: FlowNodeStatus) -> Color {
        switch status {
        case .idle: return .gray
        case .running: return .blue
        case .completed: return .green
        case .error: return .red
        }
    }
}
