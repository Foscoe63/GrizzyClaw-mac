import GrizzyClawAgent
import GrizzyClawCore
import SwiftUI

/// First-run setup: provider → model → test → ready (slash / tray / chat-first).
struct LocalSetupWizardView: View {
    @ObservedObject var configStore: ConfigStore
    @ObservedObject var workspaceStore: WorkspaceStore
    var selectedWorkspaceId: String?
    var onFinished: () -> Void

    @StateObject private var doc = ConfigYamlDocument()
    @State private var step = 0
    @State private var provider = Self.defaultProviderId
    @State private var modelId = Self.defaultModel(for: Self.defaultProviderId)
    @State private var apiKey = ""
    @State private var statusMessage: String?
    @State private var statusIsError = false
    @State private var busy = false
    @State private var testSucceeded = false

    private static var defaultProviderId: String {
        #if arch(arm64)
        HostArchitecture.isAppleSilicon ? "mlx" : "ollama"
        #else
        "ollama"
        #endif
    }

    private var providerChoices: [(id: String, title: String, detail: String)] {
        var rows: [(String, String, String)] = []
        #if arch(arm64)
        if HostArchitecture.isAppleSilicon {
            rows.append(("mlx", "MLX (on-device)", "Runs locally on Apple silicon. First chat may download weights."))
        }
        #endif
        rows.append(("ollama", "Ollama", "Local server at http://localhost:11434"))
        rows.append(("lmstudio", "LM Studio", "OpenAI-compatible local server (port 1234)"))
        rows.append(("openai", "OpenAI", "Cloud API — requires an API key"))
        rows.append(("anthropic", "Anthropic", "Cloud API — requires an API key"))
        return rows.map { (id: $0.0, title: $0.1, detail: $0.2) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Set up chat")
                .font(.title2.weight(.semibold))
            Text(step < 3 ? "Choose a provider, pick a model, then test. Chat is the home surface after that." : "You're ready — chat first, slash commands, menu bar extra.")
                .foregroundStyle(.secondary)
            Picker("Step", selection: $step) {
                Text("1. Provider").tag(0)
                Text("2. Model").tag(1)
                Text("3. Test").tag(2)
                Text("4. Ready").tag(3)
            }
            .pickerStyle(.segmented)
            .disabled(busy)

            Group {
                switch step {
                case 0: providerStep
                case 1: modelStep
                case 3: readyStep
                default: testStep
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            if let statusMessage {
                Text(statusMessage)
                    .font(.caption)
                    .foregroundStyle(statusIsError ? Color.red : Color.secondary)
                    .textSelection(.enabled)
            }

            HStack {
                Button("Skip") { finish(completed: true) }
                    .disabled(busy)
                Spacer()
                if step > 0 {
                    Button("Back") { step -= 1 }
                        .disabled(busy)
                }
                if step < 2 {
                    Button("Continue") { advanceFromCurrentStep() }
                        .keyboardShortcut(.defaultAction)
                        .disabled(busy)
                } else if step == 3 {
                    Button("Start chatting") { finish(completed: true) }
                        .keyboardShortcut(.defaultAction)
                        .buttonStyle(.borderedProminent)
                } else if testSucceeded {
                    Button("Continue") { step = 3 }
                        .keyboardShortcut(.defaultAction)
                        .buttonStyle(.borderedProminent)
                } else {
                    Button(busy ? "Testing…" : "Test & Finish") {
                        Task { await testAndFinish() }
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(busy)
                    .buttonStyle(.borderedProminent)
                }
            }
        }
        .padding(24)
        .frame(minWidth: 520, minHeight: 380)
        .onAppear {
            doc.reload()
            let existing = doc.string("default_llm_provider", default: Self.defaultProviderId)
            if providerChoices.contains(where: { $0.id == existing }) {
                provider = existing
                modelId = Self.defaultModel(for: existing)
            }
        }
    }

    private var providerStep: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(providerChoices, id: \.id) { row in
                Button {
                    provider = row.id
                    modelId = Self.defaultModel(for: row.id)
                } label: {
                    HStack(alignment: .top) {
                        Image(systemName: provider == row.id ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(provider == row.id ? Color.accentColor : Color.secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.title).font(.headline)
                            Text(row.detail).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding(10)
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .fill(provider == row.id ? Color.accentColor.opacity(0.12) : Color.secondary.opacity(0.06))
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var readyStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Chat is home", systemImage: "bubble.left.and.bubble.right")
            Text("The sidebar keeps Chat, Workspaces, Memory, and Settings up front. Everything else is under More.")
                .font(.callout)
                .foregroundStyle(.secondary)
            Label("Slash commands", systemImage: "slash.circle")
            Text("Type /help in the composer. /new, /model, /provider, /memory, and /simple stay local — they don’t call the model.")
                .font(.callout)
                .foregroundStyle(.secondary)
            Label("Menu bar", systemImage: "menubar.arrow.up.rectangle")
            Text("Use the pawprint extra to show the window or quit without hunting through the Dock.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    private var modelStep: some View {
        Form {
            switch provider {
            case "mlx":
                TextField("Hugging Face repo id", text: $modelId)
                Text("Example: mlx-community/Llama-3.2-3B-Instruct-4bit")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            case "ollama":
                TextField("Ollama model", text: $modelId)
                TextField("Ollama URL", text: doc.bindingString("ollama_url", default: "http://localhost:11434"))
            case "lmstudio":
                TextField("LM Studio model", text: $modelId)
                TextField("LM Studio URL", text: doc.bindingString("lmstudio_url", default: "http://localhost:1234/v1"))
            case "openai":
                TextField("OpenAI model", text: $modelId)
                SecureField("OpenAI API key", text: $apiKey)
            case "anthropic":
                TextField("Anthropic model", text: $modelId)
                SecureField("Anthropic API key", text: $apiKey)
            default:
                TextField("Model", text: $modelId)
            }
        }
        .formStyle(.grouped)
    }

    private var testStep: some View {
        VStack(alignment: .leading, spacing: 8) {
            LabeledContent("Provider", value: provider)
            LabeledContent("Model", value: modelId)
            Text("This writes Preferences + the active workspace, then pings the provider.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func advanceFromCurrentStep() {
        statusMessage = nil
        if step == 0 {
            step = 1
            return
        }
        if step == 1 {
            if modelId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                statusIsError = true
                statusMessage = "Enter a model id."
                return
            }
            if (provider == "openai" || provider == "anthropic"),
               apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            {
                statusIsError = true
                statusMessage = "Enter an API key for \(provider)."
                return
            }
            step = 2
        }
    }

    private func persistConfiguration() throws {
        doc.reload()
        doc.set("default_llm_provider", value: provider)
        switch provider {
        case "mlx":
            doc.set("mlx_model", value: modelId)
        case "ollama":
            doc.set("ollama_model", value: modelId)
        case "lmstudio":
            doc.set("lmstudio_model", value: modelId)
        case "openai":
            doc.set("openai_model", value: modelId)
            if !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                doc.set("openai_api_key", value: apiKey)
                _ = GrizzyClawKeychain.setString(apiKey, for: .openaiApiKey)
            }
        case "anthropic":
            doc.set("anthropic_model", value: modelId)
            if !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                doc.set("anthropic_api_key", value: apiKey)
                _ = GrizzyClawKeychain.setString(apiKey, for: .anthropicApiKey)
            }
        default:
            break
        }
        try doc.save()
        configStore.reload()

        if let wid = selectedWorkspaceId ?? workspaceStore.index?.activeWorkspaceId,
           let ws = workspaceStore.index?.workspaces.first(where: { $0.id == wid })
        {
            try workspaceStore.saveWorkspaceFullEditor(
                id: wid,
                name: ws.name,
                description: ws.description,
                icon: ws.icon ?? "🤖",
                color: ws.color ?? "#5B8DEF",
                avatarPath: ws.avatarPath,
                configPatch: [
                    "llm_provider": .string(provider),
                    "llm_model": .string(modelId),
                ]
            )
        }
    }

    private func testAndFinish() async {
        busy = true
        statusMessage = nil
        statusIsError = false
        defer { busy = false }
        do {
            try persistConfiguration()
        } catch {
            statusIsError = true
            statusMessage = error.localizedDescription
            return
        }
        guard let wid = selectedWorkspaceId ?? workspaceStore.index?.activeWorkspaceId,
              let ws = workspaceStore.index?.workspaces.first(where: { $0.id == wid })
        else {
            statusIsError = false
            statusMessage = "Saved. Create a workspace to test the connection."
            testSucceeded = true
            return
        }
        let secrets = (try? UserConfigLoader.loadSecretsWithKeychain()) ?? .empty
        let resolved: ResolvedLLMStreamRequest
        do {
            resolved = try ChatParameterResolver.resolve(
                user: configStore.snapshot,
                routing: configStore.routingExtras,
                secrets: secrets,
                workspace: ws,
                guiLlmOverride: nil
            )
        } catch {
            statusIsError = true
            statusMessage = error.localizedDescription
            return
        }
        let ping = await ChatConnectionTest.ping(resolved: resolved)
        if ping.ok {
            statusIsError = false
            statusMessage = ping.message
            testSucceeded = true
            step = 3
        } else {
            statusIsError = true
            statusMessage = ping.message
        }
    }

    private func finish(completed: Bool) {
        if completed {
            LocalSetupWizardGate.markCompleted()
        }
        onFinished()
    }

    private static func defaultModel(for provider: String) -> String {
        switch provider {
        case "mlx": return "mlx-community/Llama-3.2-3B-Instruct-4bit"
        case "ollama": return "llama3.2"
        case "lmstudio": return "local-model"
        case "openai": return "gpt-4o"
        case "anthropic": return "claude-sonnet-4-5-20250929"
        default: return "llama3.2"
        }
    }
}
