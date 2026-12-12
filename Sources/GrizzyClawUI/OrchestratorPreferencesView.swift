import GrizzyClawCore
import SwiftUI

/// Preferences → Orchestrator: identity, generation, and delegation for the built-in agent.
struct OrchestratorPreferencesView: View {
    @ObservedObject var workspaceStore: WorkspaceStore

    @State private var displayName: String = ""
    @State private var systemPrompt: String = ""
    @State private var temperature: Double = 0.7
    @State private var useCustomTemperature = false
    @State private var maxTokens: Int = 16384
    @State private var useCustomMaxTokens = false
    @State private var disableTools = false
    @State private var imageDelegation = false
    @State private var appleScriptDelegation = false
    @State private var spawnPermission: OrchestratorPermissionPolicy = .ask
    @State private var spawnToolAccess: OrchestratorSpawnToolAccess = .none
    @State private var maxChildTokens = 8192
    @State private var maxChildTurns = 8
    @State private var maxChildToolCalls = 16
    @State private var maxElapsedSeconds = 120
    @State private var maxParallelSpawns = 3
    @State private var spawnableIDs: Set<String> = []
    @State private var spawnableModelsText = ""
    @State private var localHandoff = true
    @State private var ramSafety = true
    @State private var coexistence = false
    @State private var saveTask: Task<Void, Never>?
    @State private var loaded = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                capabilityStrip
                identityCard
                generationCard
                delegationCard
                handoffCard
                HStack {
                    Button("Restore Defaults") { restoreDefaults() }
                    Spacer()
                    Text("Saves automatically")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding()
        }
        .onAppear(perform: load)
        .onDisappear { flushSave() }
        .onChange(of: displayName) { _, _ in scheduleSave() }
        .onChange(of: systemPrompt) { _, _ in scheduleSave() }
        .onChange(of: temperature) { _, _ in scheduleSave() }
        .onChange(of: useCustomTemperature) { _, _ in scheduleSave() }
        .onChange(of: maxTokens) { _, _ in scheduleSave() }
        .onChange(of: useCustomMaxTokens) { _, _ in scheduleSave() }
        .onChange(of: disableTools) { _, _ in scheduleSave() }
        .onChange(of: imageDelegation) { _, _ in scheduleSave() }
        .onChange(of: appleScriptDelegation) { _, _ in scheduleSave() }
        .onChange(of: spawnPermission) { _, _ in scheduleSave() }
        .onChange(of: spawnToolAccess) { _, _ in scheduleSave() }
        .onChange(of: maxChildTokens) { _, _ in scheduleSave() }
        .onChange(of: maxChildTurns) { _, _ in scheduleSave() }
        .onChange(of: maxChildToolCalls) { _, _ in scheduleSave() }
        .onChange(of: maxElapsedSeconds) { _, _ in scheduleSave() }
        .onChange(of: maxParallelSpawns) { _, _ in scheduleSave() }
        .onChange(of: spawnableIDs) { _, _ in scheduleSave() }
        .onChange(of: spawnableModelsText) { _, _ in scheduleSave() }
        .onChange(of: localHandoff) { _, _ in scheduleSave() }
        .onChange(of: ramSafety) { _, _ in scheduleSave() }
        .onChange(of: coexistence) { _, _ in scheduleSave() }
        .onReceive(NotificationCenter.default.publisher(for: .grizzyClawOrchestratorDidChange)) { _ in
            if saveTask == nil { load() }
        }
    }

    private var previewName: String {
        let t = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? OrchestratorConfiguration.builtInDisplayName : t
    }

    private var capabilityStrip: some View {
        HStack(alignment: .top, spacing: 12) {
            capTile(icon: "slider.horizontal.3", title: "Configures GrizzyClaw", caption: "Inspects live state and applies settings after you approve.")
            capTile(icon: "point.3.connected.trianglepath.dotted", title: "Delegates work", caption: "Spawns the workspaces and models you allow, within budgets.")
            capTile(icon: "person.text.rectangle", title: "Yours to shape", caption: "Rename it and give it a persona under Identity.")
        }
    }

    private func capTile(icon: String, title: String, caption: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .foregroundStyle(.tint)
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
            }
            Text(caption)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.secondary.opacity(0.08))
        )
    }

    private var identityCard: some View {
        GroupBox("Identity") {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    ZStack {
                        Circle().fill(Color.accentColor.opacity(0.18))
                        Text(String(previewName.prefix(1)).uppercased())
                            .font(.title2.weight(.semibold))
                    }
                    .frame(width: 44, height: 44)
                    TextField("Name", text: $displayName)
                        .textFieldStyle(.roundedBorder)
                }
                Text("Leave blank to keep “\(OrchestratorConfiguration.builtInDisplayName)”. Shown in chat and inspect.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("System Prompt (persona)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextEditor(text: $systemPrompt)
                    .font(.system(size: 13, design: .monospaced))
                    .frame(minHeight: 140)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.3)))
                Text("Optional. Appended to the built-in Orchestrator instructions.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
        }
    }

    private var generationCard: some View {
        GroupBox("Generation") {
            VStack(alignment: .leading, spacing: 12) {
                Toggle("Override temperature", isOn: $useCustomTemperature)
                if useCustomTemperature {
                    HStack {
                        Slider(value: $temperature, in: 0...2, step: 0.1)
                        Text(String(format: "%.1f", temperature))
                            .monospacedDigit()
                            .frame(width: 36, alignment: .trailing)
                    }
                    Text("Randomness (0–2). Higher = more creative. Workspace temperature still wins when set.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Toggle("Override max output tokens", isOn: $useCustomMaxTokens)
                if useCustomMaxTokens {
                    Stepper(value: $maxTokens, in: 256...65536, step: 1024) {
                        Text("Max output tokens: \(maxTokens)")
                    }
                    Text("Per-response cap for the Orchestrator overlay. Workspace max_tokens still wins when set.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Toggle("Disable Orchestrator helper tools", isOn: $disableTools)
                Text("When on, inspect / help / config guidance is omitted from the prompt. Workspace MCP tools stay available.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
        }
    }

    private var delegationCard: some View {
        GroupBox("Delegation") {
            VStack(alignment: .leading, spacing: 14) {
                Text("Main Chat Capabilities")
                    .font(.headline)
                Text("The Orchestrator may use these helpers. Browser Use and Computer Use remain specialist-workspace-only.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Toggle("Image", isOn: $imageDelegation)
                Text("Generate or edit images when bundled image tools are available.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Toggle("AppleScript", isOn: $appleScriptDelegation)
                Text("Use AppleScript helpers for Mac queries and approved automation.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Divider()

                Text("Main Chat Spawn")
                    .font(.headline)
                Text(spawnReadiness)
                    .font(.caption)
                    .foregroundStyle(spawnableIDs.isEmpty ? Color.orange : Color.secondary)
                Text("Choose the workspaces the Orchestrator may delegate to. New workspaces join automatically; uncheck to remove (persists).")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                let workspaces = workspaceStore.index?.workspaces ?? []
                if workspaces.isEmpty {
                    Text("No workspaces yet.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(workspaces) { ws in
                        Toggle(isOn: spawnBinding(id: ws.id)) {
                            Text("\(ws.icon ?? "🤖") \(ws.name)")
                        }
                    }
                }

                Text("Optional model allow-list (comma-separated ids)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("e.g. llama3.2, gpt-4o", text: $spawnableModelsText)
                    .textFieldStyle(.roundedBorder)

                Picker("Spawn permission", selection: $spawnPermission) {
                    ForEach(OrchestratorPermissionPolicy.allCases, id: \.self) { policy in
                        Text(policy.displayName).tag(policy)
                    }
                }
                Picker("Child tool access", selection: $spawnToolAccess) {
                    ForEach(OrchestratorSpawnToolAccess.allCases, id: \.self) { access in
                        Text(access.displayName).tag(access)
                    }
                }

                Stepper(value: $maxChildTokens, in: 256...128000, step: 256) {
                    Text("Child max tokens: \(maxChildTokens)")
                }
                Stepper(value: $maxChildTurns, in: 1...64) {
                    Text("Child max turns: \(maxChildTurns)")
                }
                Stepper(value: $maxChildToolCalls, in: 1...128) {
                    Text("Child max tool calls: \(maxChildToolCalls)")
                }
                Stepper(value: $maxElapsedSeconds, in: 0...3600, step: 15) {
                    Text("Child timeout: \(maxElapsedSeconds == 0 ? "none" : "\(maxElapsedSeconds)s")")
                }
                Stepper(value: $maxParallelSpawns, in: 1...16) {
                    Text("Max parallel spawns: \(maxParallelSpawns)")
                }
            }
            .padding(.vertical, 4)
        }
    }

    private var spawnReadiness: String {
        let configured = spawnableIDs.count + spawnableModelsText.split(separator: ",").count
        if configured == 0 { return "Spawn unavailable — add at least one workspace or model." }
        return "\(spawnableIDs.count) workspace(s) spawnable."
    }

    private var handoffCard: some View {
        GroupBox("Local Handoff & RAM Safety") {
            VStack(alignment: .leading, spacing: 10) {
                Toggle("Local Orchestrator Handoff", isOn: $localHandoff)
                Text("When the main chat model is on-device, budget RAM before starting a local helper. Cloud orchestrators skip this.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Toggle("RAM-Safety Preflight", isOn: $ramSafety)
                Text("Refuse before starting a child if this Mac cannot fit an estimated local-model footprint. The chat model stays loaded.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Toggle("Keep Chat Model Loaded (Coexistence)", isOn: $coexistence)
                Text("Experimental: keep parent and child resident when RAM projections admit both. Tight RAM always falls back to handoff.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                let decision = OrchestratorRAMSafety.preflight(
                    configuration: currentConfiguration(),
                    childCount: 1
                )
                Text(decision.reason)
                    .font(.caption)
                    .foregroundStyle(decision.allowed ? Color.secondary : Color.orange)
            }
            .padding(.vertical, 4)
        }
    }

    private func spawnBinding(id: String) -> Binding<Bool> {
        Binding(
            get: { spawnableIDs.contains(id) },
            set: { on in
                if on { spawnableIDs.insert(id) } else { spawnableIDs.remove(id) }
            }
        )
    }

    private func load() {
        let cfg = OrchestratorConfigurationStore.load()
        displayName = cfg.displayName ?? ""
        systemPrompt = cfg.systemPrompt
        if let t = cfg.temperature {
            useCustomTemperature = true
            temperature = t
        } else {
            useCustomTemperature = false
            temperature = 0.7
        }
        if let m = cfg.maxTokens {
            useCustomMaxTokens = true
            maxTokens = m
        } else {
            useCustomMaxTokens = false
            maxTokens = 16384
        }
        disableTools = cfg.disableTools
        imageDelegation = cfg.imageDelegationEnabled
        appleScriptDelegation = cfg.appleScriptDelegationEnabled
        spawnPermission = cfg.spawnPermission
        spawnToolAccess = cfg.spawnToolAccess
        let b = cfg.budgets.normalized
        maxChildTokens = b.maxChildTokens
        maxChildTurns = b.maxChildTurns
        maxChildToolCalls = b.maxChildToolCalls
        maxElapsedSeconds = b.maxElapsedSeconds
        maxParallelSpawns = b.maxParallelSpawns
        spawnableIDs = Set(cfg.spawnableWorkspaceIDs)
        spawnableModelsText = cfg.spawnableModelNames.joined(separator: ", ")
        localHandoff = cfg.localHandoffEnabled
        ramSafety = cfg.ramSafetyPreflightEnabled
        coexistence = cfg.coexistenceEnabled
        loaded = true
    }

    private func currentConfiguration() -> OrchestratorConfiguration {
        let models = spawnableModelsText
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let existing = OrchestratorConfigurationStore.load()
        return OrchestratorConfiguration(
            displayName: displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? nil : displayName.trimmingCharacters(in: .whitespacesAndNewlines),
            systemPrompt: systemPrompt,
            temperature: useCustomTemperature ? temperature : nil,
            maxTokens: useCustomMaxTokens ? maxTokens : nil,
            disableTools: disableTools,
            imageDelegationEnabled: imageDelegation,
            appleScriptDelegationEnabled: appleScriptDelegation,
            spawnableWorkspaceIDs: Array(spawnableIDs).sorted(),
            spawnableModelNames: models,
            spawnPermission: spawnPermission,
            budgets: OrchestratorBudgets(
                maxChildTokens: maxChildTokens,
                maxChildTurns: maxChildTurns,
                maxChildToolCalls: maxChildToolCalls,
                maxElapsedSeconds: maxElapsedSeconds,
                maxParallelSpawns: maxParallelSpawns
            ),
            spawnToolAccess: spawnToolAccess,
            localHandoffEnabled: localHandoff,
            ramSafetyPreflightEnabled: ramSafety,
            coexistenceEnabled: coexistence,
            didSeedExistingWorkspaces: existing.didSeedExistingWorkspaces
        )
    }

    private func scheduleSave() {
        guard loaded else { return }
        saveTask?.cancel()
        saveTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard !Task.isCancelled else { return }
            persist()
            saveTask = nil
        }
    }

    private func flushSave() {
        saveTask?.cancel()
        saveTask = nil
        if loaded { persist() }
    }

    private func persist() {
        OrchestratorConfigurationStore.save(currentConfiguration())
    }

    private func restoreDefaults() {
        displayName = ""
        systemPrompt = ""
        useCustomTemperature = false
        temperature = 0.7
        useCustomMaxTokens = false
        maxTokens = 16384
        disableTools = false
        imageDelegation = false
        appleScriptDelegation = false
        spawnPermission = .ask
        spawnToolAccess = .none
        maxChildTokens = 8192
        maxChildTurns = 8
        maxChildToolCalls = 16
        maxElapsedSeconds = 120
        maxParallelSpawns = 3
        localHandoff = true
        ramSafety = true
        coexistence = false
        persist()
    }
}
