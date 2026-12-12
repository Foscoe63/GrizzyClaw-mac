import AppKit
import GrizzyClawAgent
import GrizzyClawCore
import GrizzyClawMLX
import Security
import SwiftUI

/// Native `Preferences` window matching Python `SettingsDialog` (`settings_dialog.py`): title, 13 tabs, Save / Close.
public struct PreferencesMainView: View {
    @StateObject private var doc = ConfigYamlDocument()
    @ObservedObject var configStore: ConfigStore
    @ObservedObject var workspaceStore: WorkspaceStore
    @ObservedObject var guiChatPrefs: GuiChatPrefsStore

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openWindow) private var openWindow

    @State private var selectedTab = 0
    @State private var settingsSearch = ""
    @FocusState private var settingsSearchFocused: Bool
    @State private var saveButtonTitle = "Save"
    @State private var saveError: String?
    @State private var llmRefreshBusy = false
    @State private var llmFetchOllama: [String]?
    @State private var llmFetchLmStudio: [String]?
    @State private var llmFetchLmV1: [String]?
    @State private var llmFetchOpenAI: [String]?
    @State private var llmFetchAnthropic: [String]?
    @State private var llmFetchOpenRouter: [String]?
    @State private var llmFetchCursor: [String]?
    @State private var llmFetchZen: [String]?
    @State private var llmFetchOmlx: [String]?
    @State private var llmFetchVmlx: [String]?
    @State private var llmFetchCustom: [String]?
    #if arch(arm64)
    @State private var llmFetchMLX: [String]?
    @State private var mlxDownloadRepoID = ""
    @State private var mlxPrefetchBusy = false
    #endif
    @State private var llmModelFetchAlert: String?
    @State private var expandedLlmProviderIds: Set<String> = []
    @State private var telegramTesting = false
    @State private var telegramTestMessage: String?
    @State private var daemonStatusText = "Checking…"
    @State private var daemonGatewayHint = ""
    @State private var daemonBusy = false
    @State private var nativeDaemonRunning = false
    @State private var daemonGatewayOK = false
    @State private var daemonSocketPresent = false
    @State private var daemonTimer: Timer?

    private var tabTitles: [String] { PreferencesSearchCatalog.tabTitles }

    public init(configStore: ConfigStore, workspaceStore: WorkspaceStore, guiChatPrefs: GuiChatPrefsStore) {
        self.configStore = configStore
        self.workspaceStore = workspaceStore
        self.guiChatPrefs = guiChatPrefs
    }

    public var body: some View {
        VStack(spacing: 0) {
            headerBar
            if !searchHits.isEmpty {
                searchResultsList
            }
            tabButtonGrid
            Divider()
            Group {
                switch selectedTab {
                case 0: PreferencesGeneralForm(doc: doc)
                case 1: llmTab
                case 2: telegramTab
                case 3: whatsappTab
                case 4: appearanceTab
                case 5: daemonTab
                case 6: promptsTab
                case 7: clawHubTab
                case 8: mcpTab
                case 9: swarmTab
                case 10: securityTab
                case 11: integrationsTab
                case 12: orchestratorTab
                case 13: LocalModelsMainView(configStore: configStore, workspaceStore: workspaceStore)
                case 14: AllowedDirectoriesPreferencesView(doc: doc, configStore: configStore, workspaceStore: workspaceStore)
                case 15: GooglePreferencesView()
                default: EmptyView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            footerBar
        }
        .background(PreferencesPanelChromeBackground())
        .environment(\.preferencesThemeName, preferencesThemeName)
        .preferredColorScheme(AppearanceTheme.resolvedColorScheme(for: preferencesThemeName))
        .tint(PreferencesTheme.controlTint(theme: preferencesThemeName))
        .frame(minWidth: 700, minHeight: 550)
        .onChange(of: settingsSearch) { _, query in
            jumpToFirstSearchHitIfNeeded(query)
        }
        .background {
            Button("") { settingsSearchFocused = true }
                .keyboardShortcut("f", modifiers: .command)
                .opacity(0)
                .accessibilityHidden(true)
        }
        .onAppear {
            doc.reload()
            configStore.applyThemePreview(doc.string("theme", default: "Light"))
            refreshDaemonStatus()
            daemonTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { _ in
                Task { @MainActor in
                    refreshDaemonStatus()
                }
            }
        }
        .onDisappear {
            daemonTimer?.invalidate()
            daemonTimer = nil
        }
        .alert("GrizzyClaw", isPresented: Binding(
            get: { telegramTestMessage != nil },
            set: { if !$0 { telegramTestMessage = nil } }
        )) {
            Button("OK", role: .cancel) { telegramTestMessage = nil }
        } message: {
            Text(telegramTestMessage ?? "")
        }
        .alert("Models", isPresented: Binding(
            get: { llmModelFetchAlert != nil },
            set: { if !$0 { llmModelFetchAlert = nil } }
        )) {
            Button("OK", role: .cancel) { llmModelFetchAlert = nil }
        } message: {
            Text(llmModelFetchAlert ?? "")
        }
    }

    private var preferencesThemeName: String {
        doc.string("theme", default: "Light")
    }

    private var themePickerBinding: Binding<String> {
        Binding(
            get: { doc.string("theme", default: "Light") },
            set: { newValue in
                doc.set("theme", value: newValue)
                configStore.applyThemePreview(newValue)
            }
        )
    }

    private var headerBar: some View {
        HStack(spacing: 12) {
            Text("Preferences")
                .font(.system(size: 18, weight: .bold))
            Spacer()
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Search settings", text: $settingsSearch)
                    .textFieldStyle(.plain)
                    .focused($settingsSearchFocused)
                    .frame(minWidth: 180, maxWidth: 280)
                if !settingsSearch.isEmpty {
                    Button {
                        settingsSearch = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Clear search")
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.secondary.opacity(0.12))
            )
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
        .overlay(alignment: .bottom) {
            Divider().opacity(0.35)
        }
    }

    private var searchHits: [PreferencesSearchHit] {
        PreferencesSearchCatalog.hits(query: settingsSearch)
    }

    private var visibleTabIndexes: [Int] {
        let q = settingsSearch.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty { return Array(tabTitles.indices) }
        let hits = PreferencesSearchCatalog.matchingTabIndexes(query: q)
        if hits.isEmpty { return Array(tabTitles.indices) }
        return tabTitles.indices.filter { hits.contains($0) }
    }

    private var searchResultsList: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(searchHits.count) match\(searchHits.count == 1 ? "" : "es")")
                .font(.caption)
                .foregroundStyle(.secondary)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(searchHits) { hit in
                        Button {
                            selectedTab = hit.tabIndex
                        } label: {
                            HStack {
                                Text(hit.tabTitle)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .frame(width: 110, alignment: .leading)
                                Text(hit.label)
                                    .font(.system(size: 13))
                                    .foregroundStyle(.primary)
                                Spacer()
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(selectedTab == hit.tabIndex ? Color.accentColor.opacity(0.15) : Color.clear)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(maxHeight: 140)
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 8)
    }

    private func jumpToFirstSearchHitIfNeeded(_ query: String) {
        let hits = PreferencesSearchCatalog.matchingTabIndexes(query: query)
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        guard !hits.contains(selectedTab), let first = hits.sorted().first else { return }
        selectedTab = first
    }

    private var tabButtonGrid: some View {
        let cols = Array(repeating: GridItem(.flexible(minimum: 80), spacing: 6), count: 6)
        return LazyVGrid(columns: cols, spacing: 6) {
            ForEach(visibleTabIndexes, id: \.self) { idx in
                let title = tabTitles[idx]
                Button {
                    selectedTab = idx
                } label: {
                    Text(title)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .padding(.horizontal, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(
                                    selectedTab == idx
                                        ? PreferencesTheme.tabSelectedFill(theme: preferencesThemeName)
                                        : Color.clear
                                )
                        )
                        .foregroundStyle(selectedTab == idx ? Color.white : Color.primary.opacity(0.92))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .overlay(alignment: .bottom) {
            Divider().opacity(0.35)
        }
    }

    private var footerBar: some View {
        HStack {
            if let saveError {
                Text(saveError)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            if let err = doc.lastLoadError {
                Text(err)
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            Spacer()
            Button("Close") {
                saveToDisk()
                dismiss()
            }
            .keyboardShortcut(.cancelAction)
            Button(saveButtonTitle) {
                saveToDisk(showSavedFeedback: true)
            }
            .keyboardShortcut(.defaultAction)
            .buttonStyle(.borderedProminent)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
    }

    private func saveToDisk(showSavedFeedback: Bool = false) {
        saveError = nil
        do {
            try persistProviderURLsAndPropagate()
            if showSavedFeedback {
                saveButtonTitle = "Saved!"
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                    saveButtonTitle = "Save"
                }
            }
        } catch {
            saveError = error.localizedDescription
        }
    }

    /// Writes Preferences (including live URL fields) to `config.yaml`, reloads `ConfigStore`, and clears
    /// stale workspace URL copies so chat / workspace model refresh follow the new host.
    @discardableResult
    private func persistProviderURLsAndPropagate() throws -> Int {
        let previous = configStore.snapshot
        try doc.save()
        configStore.reload()
        let current = configStore.snapshot
        let changes: [OpenAICompatBaseURLResolution.ProviderURLChange] = [
            .init(
                configKey: "lmstudio_url",
                previous: previous.lmstudioUrl,
                current: current.lmstudioUrl,
                defaultBase: OpenAICompatBaseURLResolution.effectiveLmStudioOpenAICompatDefault(current.lmstudioUrlDefault)
            ),
            .init(
                configKey: "lmstudio_v1_url",
                previous: previous.lmstudioV1Url,
                current: current.lmstudioV1Url,
                defaultBase: OpenAICompatBaseURLResolution.defaultLmStudioV1Base
            ),
            .init(
                configKey: "omlx_url",
                previous: previous.omlxUrl,
                current: current.omlxUrl,
                defaultBase: OpenAICompatBaseURLResolution.defaultOmlxVmlxBase
            ),
            .init(
                configKey: "vmlx_url",
                previous: previous.vmlxUrl,
                current: current.vmlxUrl,
                defaultBase: OpenAICompatBaseURLResolution.defaultOmlxVmlxBase
            ),
            .init(
                configKey: "ollama_url",
                previous: previous.ollamaUrl,
                current: current.ollamaUrl,
                defaultBase: OpenAICompatBaseURLResolution.defaultOllamaBase
            ),
        ]
        // Always clear workspace keys that still point at the *previous* host OR the template default.
        // Also force-clear keys that differ from the newly saved global (Preferences is source of truth
        // for shared provider bases; per-workspace custom URLs can be re-entered in the workspace editor).
        let removed = try OpenAICompatBaseURLResolution.propagateGlobalProviderURLChanges(changes)
        var forced = 0
        let urlChanged = changes.contains {
            OpenAICompatBaseURLResolution.normalizedEquals($0.previous, $0.current) == false
        }
        if urlChanged {
            // Preferences URL edit wins: drop every workspace copy so chat/workspace refresh cannot keep the old host.
            forced = try OpenAICompatBaseURLResolution.forceClearWorkspaceProviderURLsDifferingFromGlobal([
                ("lmstudio_url", current.lmstudioUrl, OpenAICompatBaseURLResolution.defaultLmStudioOpenAICompatBase),
                ("lmstudio_v1_url", current.lmstudioV1Url, OpenAICompatBaseURLResolution.defaultLmStudioV1Base),
                ("omlx_url", current.omlxUrl, OpenAICompatBaseURLResolution.defaultOmlxVmlxBase),
                ("vmlx_url", current.vmlxUrl, OpenAICompatBaseURLResolution.defaultOmlxVmlxBase),
                ("ollama_url", current.ollamaUrl, OpenAICompatBaseURLResolution.defaultOllamaBase),
            ])
        }
        if removed + forced > 0 {
            workspaceStore.reload()
        }
        return removed + forced
    }

    /// Persist URL field changes when Preferences model refresh succeeds (chat was still reading stale disk).
    private func persistAfterProviderModelRefresh(providerLabel: String, modelCount: Int) {
        do {
            _ = try persistProviderURLsAndPropagate()
            if modelCount > 0 {
                // Keep success quiet unless we want a breadcrumb — empty already alerts.
            }
        } catch {
            llmModelFetchAlert = "Models loaded (\(modelCount)), but saving \(providerLabel) URL failed: \(error.localizedDescription)"
        }
    }

    /// Effective fallback LM Studio OpenAI-compat base URL: user-configurable `lmstudio_url_default` or the built-in.
    private func lmStudioOpenAICompatDefaultURL() -> String {
        OpenAICompatBaseURLResolution.effectiveLmStudioOpenAICompatDefault(
            doc.string("lmstudio_url_default", default: OpenAICompatBaseURLResolution.defaultLmStudioOpenAICompatBase)
        )
    }

    /// Live binding for the LM Studio OpenAI-compat URL: shows the configurable default when `lmstudio_url` is unset.
    private var lmStudioOpenAICompatURLBinding: Binding<String> {
        Binding(
            get: {
                let v = doc.string("lmstudio_url", default: "").trimmingCharacters(in: .whitespacesAndNewlines)
                return v.isEmpty ? lmStudioOpenAICompatDefaultURL() : v
            },
            set: { doc.set("lmstudio_url", value: $0) }
        )
    }

    // MARK: - Tab 1 LLM

    private var llmTab: some View {
        ScrollView {
            Form {
                LLMProviderSettingsGroup(doc: doc, expandedIds: $expandedLlmProviderIds, id: "ollama", title: "Ollama (Local)") {
                    TextField("URL:", text: doc.bindingString("ollama_url", default: "http://localhost:11434"))
                    Text("Default: http://localhost:11434").font(.caption).foregroundStyle(.secondary)
                    LLMModelField(
                        doc: doc,
                        modelKey: "ollama_model",
                        defaultModel: "llama3.2",
                        seeds: [
                            "gpt-oss:20b", "llama3.2", "llama3.2:1b", "llama3.2:3b",
                            "llama3.1", "llama3.1:70b", "llama3.1:405b",
                            "mistral", "mixtral", "codellama",
                            "phi3", "qwen2.5", "gemma2",
                        ],
                        fetched: $llmFetchOllama,
                        isRefreshing: $llmRefreshBusy
                    ) {
                        let r = await ModelListFetch.ollamaTagNames(baseURL: doc.string("ollama_url", default: "http://localhost:11434"))
                        if r.isEmpty {
                            await MainActor.run { llmModelFetchAlert = "No models found for this provider." }
                        }
                        return r
                    }
                    Toggle("Show in Workspace API Keys", isOn: Binding(
                        get: { doc.isWorkspaceProviderEnabled(id: "ollama") },
                        set: { doc.setWorkspaceProviderEnabled(id: "ollama", enabled: $0) }
                    ))
                    .help("If checked, workspaces can override the API key for this provider (Ollama usually does not need one).")
                }

                LLMProviderSettingsGroup(doc: doc, expandedIds: $expandedLlmProviderIds, id: "lmstudio", title: "LM Studio (OpenAI-compatible)") {
                    Text("Provider id: lmstudio — OpenAI-compatible HTTP API at /v1/chat/completions.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("URL:", text: lmStudioOpenAICompatURLBinding)
                    TextField("Default URL (fallback when URL is empty):", text: doc.bindingString("lmstudio_url_default", default: OpenAICompatBaseURLResolution.defaultLmStudioOpenAICompatBase))
                    Text("Change the default to your LM Studio host, e.g. http://192.168.1.176:1234/v1. Workspaces without their own URL fall back to this value.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    LLMModelField(
                        doc: doc,
                        modelKey: "lmstudio_model",
                        defaultModel: "local-model",
                        seeds: ["local-model", "llama-3.2-1b", "llama-3.2-3b", "mistral-7b", "phi-3-mini"],
                        fetched: $llmFetchLmStudio,
                        isRefreshing: $llmRefreshBusy
                    ) {
                        let r = await ModelListFetch.lmStudioOpenAINativeModelIds(
                            lmstudioOpenAICompatURL: doc.string("lmstudio_url", default: lmStudioOpenAICompatDefaultURL()),
                            apiKey: doc.optionalString("lmstudio_api_key")
                        )
                        await MainActor.run {
                            persistAfterProviderModelRefresh(providerLabel: "LM Studio", modelCount: r.count)
                            if r.isEmpty {
                                llmModelFetchAlert = "No models found for this provider."
                            }
                        }
                        return r
                    }
                    SecureField("API Key:", text: doc.bindingOptionalStringNull("lmstudio_api_key"))
                        .textContentType(.password)
                    Text("Optional — for remote LM Studio or proxy auth").font(.caption).foregroundStyle(.secondary)
                    Text("Refreshing models also saves this URL so chat and workspaces use the same host.")
                        .font(.caption)
                        .italic()
                        .foregroundStyle(.secondary)
                    Toggle("Show in Workspace API Keys", isOn: Binding(
                        get: { doc.isWorkspaceProviderEnabled(id: "lmstudio") },
                        set: { doc.setWorkspaceProviderEnabled(id: "lmstudio", enabled: $0) }
                    ))
                    .help("If checked, workspaces can override the API key for this provider (LM Studio usually does not need one).")
                }

                LLMProviderSettingsGroup(doc: doc, expandedIds: $expandedLlmProviderIds, id: "omlx", title: "oMLX (local, Apple Silicon)") {
                    Text("Provider id: omlx — OpenAI-compatible HTTP API (MLX-based server, e.g. https://github.com/jundot/omlx). Default listen URL is http://localhost:8000/v1.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("URL:", text: doc.bindingString("omlx_url", default: "http://localhost:8000/v1"))
                    Text(
                        "This Mac: http://localhost:8000/v1. Another Mac on your network: http://<ip>:<port>/v1 (oMLX must listen on 0.0.0.0, not only localhost)."
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    LLMModelField(
                        doc: doc,
                        modelKey: "omlx_model",
                        defaultModel: "",
                        seeds: [],
                        fetched: $llmFetchOmlx,
                        isRefreshing: $llmRefreshBusy
                    ) {
                        let result = await ModelListFetch.omlxOpenAICompatModelFetch(
                            omlxOpenAICompatURL: doc.string("omlx_url", default: "http://localhost:8000/v1"),
                            apiKey: doc.optionalString("omlx_api_key")
                        )
                        if result.ids.isEmpty {
                            await MainActor.run {
                                llmModelFetchAlert = result.diagnostic ?? "No models found for this provider."
                            }
                        }
                        return result.ids
                    }
                    SecureField("API Key:", text: doc.bindingOptionalStringNull("omlx_api_key"))
                        .textContentType(.password)
                    Text("Optional — set if your oMLX instance requires Bearer auth.").font(.caption).foregroundStyle(.secondary)
                    Toggle("Show in Workspace API Keys", isOn: Binding(
                        get: { doc.isWorkspaceProviderEnabled(id: "omlx") },
                        set: { doc.setWorkspaceProviderEnabled(id: "omlx", enabled: $0) }
                    ))
                    .help("If checked, workspaces can override the API key for oMLX.")
                }

                LLMProviderSettingsGroup(doc: doc, expandedIds: $expandedLlmProviderIds, id: "vmlx", title: "vMLX (local, Apple Silicon)") {
                    Text(
                        "Provider id: vmlx — OpenAI-compatible HTTP API from [vMLX](https://github.com/jjang-ai/vmlx) (`vmlx serve`). Default listen URL is http://localhost:8000/v1."
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    TextField("URL:", text: doc.bindingString("vmlx_url", default: "http://localhost:8000/v1"))
                    Text(
                        "This Mac: http://localhost:8000/v1. Another Mac: http://<ip>:<port>/v1 — run `vmlx serve --host 0.0.0.0` there. Use `--port 8001` if oMLX uses 8000."
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    LLMModelField(
                        doc: doc,
                        modelKey: "vmlx_model",
                        defaultModel: "local",
                        seeds: ["local"],
                        fetched: $llmFetchVmlx,
                        isRefreshing: $llmRefreshBusy
                    ) {
                        let result = await ModelListFetch.vmlxOpenAICompatModelFetch(
                            vmlxOpenAICompatURL: doc.string("vmlx_url", default: "http://localhost:8000/v1"),
                            apiKey: doc.optionalString("vmlx_api_key")
                        )
                        if result.ids.isEmpty {
                            await MainActor.run {
                                llmModelFetchAlert = result.diagnostic ?? "No models found for this provider."
                            }
                        }
                        return result.ids
                    }
                    SecureField("API Key:", text: doc.bindingOptionalStringNull("vmlx_api_key"))
                        .textContentType(.password)
                    Text("Optional — set if you started vMLX with `--api-key`.").font(.caption).foregroundStyle(.secondary)
                    Toggle("Show in Workspace API Keys", isOn: Binding(
                        get: { doc.isWorkspaceProviderEnabled(id: "vmlx") },
                        set: { doc.setWorkspaceProviderEnabled(id: "vmlx", enabled: $0) }
                    ))
                    .help("If checked, workspaces can override the API key for vMLX.")
                }

                LLMProviderSettingsGroup(doc: doc, expandedIds: $expandedLlmProviderIds, id: "lmstudio_v1", title: "LM Studio v1 (native API)") {
                    Text("Provider id: lmstudio_v1 — native REST (POST /api/v1/chat), stateful chat, MCP via LM Studio integrations. Distinct from OpenAI-compatible lmstudio above.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("Base URL:", text: doc.bindingString("lmstudio_v1_url", default: "http://localhost:1234"))
                    LLMModelField(
                        doc: doc,
                        modelKey: "lmstudio_v1_model",
                        defaultModel: "",
                        seeds: ["", "openai/gpt-oss-20b", "ibm/granite-4-micro", "qwen/qwen3-vl-4b"],
                        fetched: $llmFetchLmV1,
                        isRefreshing: $llmRefreshBusy
                    ) {
                        let r = await ModelListFetch.lmStudioV1ModelIds(
                            base: doc.string("lmstudio_v1_url", default: "http://localhost:1234"),
                            apiKey: doc.optionalString("lmstudio_v1_api_key")
                        )
                        await MainActor.run {
                            persistAfterProviderModelRefresh(providerLabel: "LM Studio v1", modelCount: r.count)
                            if r.isEmpty {
                                llmModelFetchAlert = "No models found for this provider."
                            }
                        }
                        return r
                    }
                    SecureField("API Key:", text: doc.bindingOptionalStringNull("lmstudio_v1_api_key"))
                        .textContentType(.password)
                    Text("Optional — for remote LM Studio v1 or proxy auth").font(.caption).foregroundStyle(.secondary)
                    Toggle("Show in Workspace API Keys", isOn: Binding(
                        get: { doc.isWorkspaceProviderEnabled(id: "lmstudio_v1") },
                        set: { doc.setWorkspaceProviderEnabled(id: "lmstudio_v1", enabled: $0) }
                    ))
                    .help("If checked, workspaces get a field to override the API key for LM Studio v1.")
                    TextField("MCP plugins:", text: doc.bindingOptionalStringNull("lmstudio_v1_mcp_plugins"))
                    Text("e.g. ddg-search, filesystem (comma-separated server labels from LM Studio mcp.json)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                LLMProviderSettingsGroup(doc: doc, expandedIds: $expandedLlmProviderIds, id: "openai", title: "OpenAI") {
                    SecureField("API Key:", text: doc.bindingOptionalStringNull("openai_api_key"))
                        .textContentType(.password)
                    Text("From platform.openai.com").font(.caption).foregroundStyle(.secondary)
                    LLMModelField(
                        doc: doc,
                        modelKey: "openai_model",
                        defaultModel: "gpt-4o",
                        seeds: ["gpt-4o", "gpt-4o-mini", "gpt-4-turbo", "gpt-4", "gpt-3.5-turbo"],
                        fetched: $llmFetchOpenAI,
                        isRefreshing: $llmRefreshBusy
                    ) {
                        let key = doc.optionalString("openai_api_key")
                        if key.isEmpty {
                            await MainActor.run { llmModelFetchAlert = "Please enter your OpenAI API key first." }
                            return []
                        }
                        let r = await ModelListFetch.openAIStyleModelIds(baseURL: "https://api.openai.com/v1", apiKey: key)
                        if r.isEmpty {
                            await MainActor.run { llmModelFetchAlert = "No models found for this provider." }
                        }
                        return r
                    }
                    Toggle("Show in Workspace API Keys", isOn: Binding(
                        get: { doc.isWorkspaceProviderEnabled(id: "openai") },
                        set: { doc.setWorkspaceProviderEnabled(id: "openai", enabled: $0) }
                    ))
                    .help("If checked, workspaces get a field to override the API key for this provider.")
                }

                LLMProviderSettingsGroup(doc: doc, expandedIds: $expandedLlmProviderIds, id: "anthropic", title: "Anthropic") {
                    SecureField("API Key:", text: doc.bindingOptionalStringNull("anthropic_api_key"))
                        .textContentType(.password)
                    Text("From console.anthropic.com").font(.caption).foregroundStyle(.secondary)
                    LLMModelField(
                        doc: doc,
                        modelKey: "anthropic_model",
                        defaultModel: "claude-sonnet-4-5-20250929",
                        seeds: [
                            "claude-sonnet-4-5-20250929", "claude-opus-4-6",
                            "claude-sonnet-4-20250514", "claude-haiku-4-5-20251001",
                            "claude-opus-4-5-20251101", "claude-opus-4-20250514",
                        ],
                        fetched: $llmFetchAnthropic,
                        isRefreshing: $llmRefreshBusy
                    ) {
                        let r = ModelListFetch.anthropicCuratedModelIds()
                        if r.isEmpty {
                            await MainActor.run { llmModelFetchAlert = "No models found for this provider." }
                        }
                        return r
                    }
                    Toggle("Prompt caching (ephemeral system cache_control)", isOn: doc.bindingBool("anthropic_prompt_caching", default: false))
                    Toggle("Show in Workspace API Keys", isOn: Binding(
                        get: { doc.isWorkspaceProviderEnabled(id: "anthropic") },
                        set: { doc.setWorkspaceProviderEnabled(id: "anthropic", enabled: $0) }
                    ))
                    .help("If checked, workspaces get a field to override the API key for this provider.")
                }

                LLMProviderSettingsGroup(doc: doc, expandedIds: $expandedLlmProviderIds, id: "openrouter", title: "OpenRouter") {
                    SecureField("API Key:", text: doc.bindingOptionalStringNull("openrouter_api_key"))
                        .textContentType(.password)
                    Text("From openrouter.ai").font(.caption).foregroundStyle(.secondary)
                    LLMModelField(
                        doc: doc,
                        modelKey: "openrouter_model",
                        defaultModel: "openai/gpt-4o",
                        seeds: [
                            "openai/gpt-4o", "openai/gpt-4o-mini",
                            "anthropic/claude-3.5-sonnet", "anthropic/claude-3-opus",
                            "google/gemini-pro-1.5", "meta-llama/llama-3.1-70b-instruct",
                        ],
                        fetched: $llmFetchOpenRouter,
                        isRefreshing: $llmRefreshBusy
                    ) {
                        let key = doc.optionalString("openrouter_api_key")
                        if key.isEmpty {
                            await MainActor.run { llmModelFetchAlert = "Please enter your OpenRouter API key first." }
                            return []
                        }
                        let r = await ModelListFetch.openRouterModelIds(apiKey: key)
                        if r.isEmpty {
                            await MainActor.run { llmModelFetchAlert = "No models found for this provider." }
                        }
                        return r
                    }
                    Toggle("Show in Workspace API Keys", isOn: Binding(
                        get: { doc.isWorkspaceProviderEnabled(id: "openrouter") },
                        set: { doc.setWorkspaceProviderEnabled(id: "openrouter", enabled: $0) }
                    ))
                    .help("If checked, workspaces get a field to override the API key for this provider.")
                }

                LLMProviderSettingsGroup(doc: doc, expandedIds: $expandedLlmProviderIds, id: "cursor", title: "Cursor") {
                    SecureField("API Key:", text: doc.bindingOptionalStringNull("cursor_api_key"))
                        .textContentType(.password)
                    TextField("URL:", text: doc.bindingString("cursor_url", default: ""))
                    LLMModelField(
                        doc: doc,
                        modelKey: "cursor_model",
                        defaultModel: "gpt-4o",
                        seeds: ["gpt-4o", "gpt-4o-mini", "cursor-default", "claude-3.5-sonnet"],
                        fetched: $llmFetchCursor,
                        isRefreshing: $llmRefreshBusy
                    ) {
                        let key = doc.optionalString("cursor_api_key")
                        let base = doc.string("cursor_url", default: "").trimmingCharacters(in: .whitespacesAndNewlines)
                        if key.isEmpty {
                            await MainActor.run { llmModelFetchAlert = "Enter API key and base URL first." }
                            return []
                        }
                        if base.isEmpty {
                            await MainActor.run { llmModelFetchAlert = "Enter an OpenAI-compatible base URL (e.g. https://api.openai.com/v1)." }
                            return []
                        }
                        let r = await ModelListFetch.openAIStyleModelIds(baseURL: base, apiKey: key)
                        if r.isEmpty {
                            await MainActor.run { llmModelFetchAlert = "No models found for this provider." }
                        }
                        return r
                    }
                    Text("api.cursor.com/v1 does not provide chat (returns 404). Use an OpenAI-compatible base URL, e.g. https://api.openai.com/v1 with an OpenAI key.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Toggle("Show in Workspace API Keys", isOn: Binding(
                        get: { doc.isWorkspaceProviderEnabled(id: "cursor") },
                        set: { doc.setWorkspaceProviderEnabled(id: "cursor", enabled: $0) }
                    ))
                    .help("If checked, workspaces get a field to override the API key for this provider.")
                }

                LLMProviderSettingsGroup(doc: doc, expandedIds: $expandedLlmProviderIds, id: "opencode_zen", title: "OpenCode Zen (hosted)") {
                    Text("API base: https://opencode.ai/zen/v1 — models: /models")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    SecureField("API Key:", text: doc.bindingOptionalStringNull("opencode_zen_api_key"))
                        .textContentType(.password)
                    Text("Zen API key (from OpenCode /connect or opencode.ai)").font(.caption).foregroundStyle(.secondary)
                    LLMModelField(
                        doc: doc,
                        modelKey: "opencode_zen_model",
                        defaultModel: "big-pickle",
                        seeds: ["big-pickle", "claude-sonnet-4-5", "gpt-5.3-codex", "minimax-m2.5-free", "glm-5"],
                        fetched: $llmFetchZen,
                        isRefreshing: $llmRefreshBusy
                    ) {
                        let key = doc.optionalString("opencode_zen_api_key")
                        if key.isEmpty {
                            await MainActor.run { llmModelFetchAlert = "Enter your OpenCode Zen API key first." }
                            return []
                        }
                        let r = await ModelListFetch.opencodeZenModelIds(apiKey: key)
                        if r.isEmpty {
                            await MainActor.run { llmModelFetchAlert = "No models found for this provider." }
                        }
                        return r
                    }
                    Text("Uses POST …/chat/completions (OpenAI-compatible). Best for models documented on that route (e.g. big-pickle, glm-5, minimax). Some Zen models use /responses or /messages only — those may not work here yet.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Link("Zen docs", destination: URL(string: "https://opencode.ai/docs/zen/")!)
                    Toggle("Show in Workspace API Keys", isOn: Binding(
                        get: { doc.isWorkspaceProviderEnabled(id: "opencode_zen") },
                        set: { doc.setWorkspaceProviderEnabled(id: "opencode_zen", enabled: $0) }
                    ))
                    .help("If checked, workspaces can override the Zen API key.")
                }

                #if arch(arm64)
                LLMProviderSettingsGroup(doc: doc, expandedIds: $expandedLlmProviderIds, id: "mlx", title: "MLX (on-device, Apple silicon)") {
                    Text("Provider id: mlx — Hugging Face Hub downloads via mlx-swift-lm 3.x; weights live under the directory below (models/…, hub/…, org/repo/, or a single model folder with config.json).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline) {
                        TextField("Models directory (empty = default)", text: doc.bindingString("mlx_models_directory", default: ""))
                        Button("Choose…") { pickMLXModelsDirectory() }
                    }
                    Text("Default: \(GrizzyClawPaths.mlxModelsDirectory.path)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("Revision / branch:", text: doc.bindingString("mlx_revision", default: "main"))
                    LLMModelField(
                        doc: doc,
                        modelKey: "mlx_model",
                        defaultModel: "mlx-community/Llama-3.2-3B-Instruct-4bit",
                        seeds: [
                            "mlx-community/Llama-3.2-3B-Instruct-4bit",
                            "mlx-community/Qwen3-4B-4bit",
                        ],
                        fetched: $llmFetchMLX,
                        isRefreshing: $llmRefreshBusy
                    ) {
                        let path = doc.optionalString("mlx_models_directory")
                        let root: URL
                        do {
                            root = try GrizzyClawPaths.mlxDownloadRoot(userConfiguredPath: path.isEmpty ? nil : path)
                        } catch {
                            await MainActor.run { llmModelFetchAlert = error.localizedDescription }
                            return []
                        }
                        let ids = MLXHubInstalledModels.listRepoIds(downloadRoot: root)
                        if ids.isEmpty {
                            await MainActor.run {
                                llmModelFetchAlert = "No models found under that folder. Each model needs its own directory with config.json (Hugging Face MLX layout). A folder of raw .mlx weight files is not enough — pick the parent folder that contains org/repo subfolders, or pick one model folder directly."
                            }
                        }
                        return ids
                    }
                    HStack(alignment: .firstTextBaseline) {
                        TextField("Hugging Face repo id to download", text: $mlxDownloadRepoID)
                            .textFieldStyle(.roundedBorder)
                        Button(mlxPrefetchBusy ? "Downloading…" : "Download") {
                            Task { await runMLXPrefetchFromPreferences() }
                        }
                        .disabled(mlxPrefetchBusy)
                    }
                    .help("Downloads / verifies weights for the given repo id using the revision above.")
                    Toggle("Show in Workspace API Keys", isOn: Binding(
                        get: { doc.isWorkspaceProviderEnabled(id: "mlx") },
                        set: { doc.setWorkspaceProviderEnabled(id: "mlx", enabled: $0) }
                    ))
                    .help("Usually unchecked — MLX has no API key; enables workspace-specific overrides if you add them later.")
                }
                #endif

                LLMProviderSettingsGroup(doc: doc, expandedIds: $expandedLlmProviderIds, id: "custom", title: "Custom Provider") {
                    TextField("Name:", text: doc.bindingString("custom_provider_name", default: "custom"))
                    Text("This name will appear in the workspace LLM provider list and the chat model picker.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("URL:", text: doc.bindingOptionalStringNull("custom_provider_url"))
                    Text("OpenAI-compatible base URL (e.g. http://localhost:8000/v1).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    SecureField("API Key:", text: doc.bindingOptionalStringNull("custom_provider_api_key"))
                        .textContentType(.password)
                    Text("Optional for local servers that do not require auth.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    LLMModelField(
                        doc: doc,
                        modelKey: "custom_provider_model",
                        defaultModel: "",
                        seeds: [],
                        fetched: $llmFetchCustom,
                        isRefreshing: $llmRefreshBusy
                    ) {
                        let url = doc.optionalString("custom_provider_url")
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                        if url.isEmpty {
                            await MainActor.run {
                                llmModelFetchAlert = "Enter the custom provider URL first."
                            }
                            return []
                        }
                        let key = doc.optionalString("custom_provider_api_key")
                        let r = await ModelListFetch.openAIStyleModelIdsOptionalAuth(
                            baseURL: url,
                            apiKey: key.isEmpty ? nil : key
                        )
                        if r.isEmpty {
                            await MainActor.run {
                                llmModelFetchAlert =
                                    "No models found at \(url). Check the URL (OpenAI-compatible …/v1) and API key."
                            }
                        }
                        return r
                    }
                    Toggle("Show in Workspace API Keys", isOn: Binding(
                        get: { doc.isCustomWorkspaceProviderEnabled() },
                        set: { doc.setCustomWorkspaceProviderEnabled($0) }
                    ))
                    .help("If checked, workspaces get a field to override the API key for this provider.")
                }

                LLMProviderSettingsGroup(doc: doc, expandedIds: $expandedLlmProviderIds, id: "gemini", title: "Google Gemini") {
                    Text("OpenAI-compatible Gemini API (`generativelanguage.googleapis.com/v1beta/openai`).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    SecureField("API Key:", text: doc.bindingOptionalStringNull("gemini_api_key"))
                        .textContentType(.password)
                    TextField("URL:", text: doc.bindingString("gemini_url", default: "https://generativelanguage.googleapis.com/v1beta/openai"))
                    LLMModelField(
                        doc: doc,
                        modelKey: "gemini_model",
                        defaultModel: "gemini-2.0-flash",
                        seeds: ["gemini-2.0-flash", "gemini-2.5-flash", "gemini-1.5-pro"],
                        fetched: $llmFetchOpenAI,
                        isRefreshing: $llmRefreshBusy
                    ) {
                        let key = doc.optionalString("gemini_api_key")
                        if key.isEmpty {
                            await MainActor.run { llmModelFetchAlert = "Enter your Gemini API key first." }
                            return []
                        }
                        let url = doc.optionalString("gemini_url")
                        let base = url.isEmpty ? "https://generativelanguage.googleapis.com/v1beta/openai" : url
                        return await ModelListFetch.openAIStyleModelIdsOptionalAuth(baseURL: base, apiKey: key)
                    }
                    Toggle("Show in Workspace API Keys", isOn: Binding(
                        get: { doc.isWorkspaceProviderEnabled(id: "gemini") },
                        set: { doc.setWorkspaceProviderEnabled(id: "gemini", enabled: $0) }
                    ))
                }

                LLMProviderSettingsGroup(doc: doc, expandedIds: $expandedLlmProviderIds, id: "azure", title: "Azure OpenAI") {
                    Text("Use your Azure OpenAI resource base URL ending in `/openai/v1` (or a deployment `/chat/completions` host).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    SecureField("API Key:", text: doc.bindingOptionalStringNull("azure_openai_api_key"))
                        .textContentType(.password)
                    TextField("URL:", text: doc.bindingOptionalStringNull("azure_openai_url"))
                    LLMModelField(
                        doc: doc,
                        modelKey: "azure_openai_model",
                        defaultModel: "gpt-4o",
                        seeds: ["gpt-4o", "gpt-4o-mini", "gpt-4.1"],
                        fetched: $llmFetchOpenAI,
                        isRefreshing: $llmRefreshBusy
                    ) {
                        let url = doc.optionalString("azure_openai_url")
                        let key = doc.optionalString("azure_openai_api_key")
                        if url.isEmpty {
                            await MainActor.run { llmModelFetchAlert = "Enter the Azure OpenAI URL first." }
                            return []
                        }
                        return await ModelListFetch.openAIStyleModelIdsOptionalAuth(baseURL: url, apiKey: key.isEmpty ? nil : key)
                    }
                    Toggle("Show in Workspace API Keys", isOn: Binding(
                        get: { doc.isWorkspaceProviderEnabled(id: "azure") },
                        set: { doc.setWorkspaceProviderEnabled(id: "azure", enabled: $0) }
                    ))
                }

                LLMProviderSettingsGroup(doc: doc, expandedIds: $expandedLlmProviderIds, id: "bedrock", title: "Amazon Bedrock") {
                    Text("Uses Bedrock ConverseStream in `bedrock_region` (Bearer API key or IAM SigV4). Set `bedrock_protocol: openai` or `bedrock_url` to use the OpenAI-compat proxy instead.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    SecureField("Bedrock API key / token:", text: doc.bindingOptionalStringNull("bedrock_api_key"))
                        .textContentType(.password)
                    TextField("Region:", text: doc.bindingString("bedrock_region", default: "us-east-1"))
                    TextField("Proxy URL (optional):", text: doc.bindingOptionalStringNull("bedrock_url"))
                    SecureField("AWS access key id:", text: doc.bindingOptionalStringNull("aws_access_key_id"))
                        .textContentType(.password)
                    SecureField("AWS secret access key:", text: doc.bindingOptionalStringNull("aws_secret_access_key"))
                        .textContentType(.password)
                    SecureField("AWS session token (optional):", text: doc.bindingOptionalStringNull("aws_session_token"))
                        .textContentType(.password)
                    TextField("Model:", text: doc.bindingString("bedrock_model", default: "anthropic.claude-sonnet-4-20250514-v1:0"))
                    Toggle("Show in Workspace API Keys", isOn: Binding(
                        get: { doc.isWorkspaceProviderEnabled(id: "bedrock") },
                        set: { doc.setWorkspaceProviderEnabled(id: "bedrock", enabled: $0) }
                    ))
                }

                LLMProviderSettingsGroup(doc: doc, expandedIds: $expandedLlmProviderIds, id: "xai", title: "xAI / Grok") {
                    SecureField("API Key:", text: doc.bindingOptionalStringNull("xai_api_key"))
                        .textContentType(.password)
                    TextField("URL:", text: doc.bindingString("xai_url", default: "https://api.x.ai/v1"))
                    LLMModelField(
                        doc: doc,
                        modelKey: "xai_model",
                        defaultModel: "grok-3",
                        seeds: ["grok-3", "grok-3-mini", "grok-2"],
                        fetched: $llmFetchOpenAI,
                        isRefreshing: $llmRefreshBusy
                    ) {
                        let key = doc.optionalString("xai_api_key")
                        if key.isEmpty {
                            await MainActor.run { llmModelFetchAlert = "Enter your xAI API key first." }
                            return []
                        }
                        let url = doc.optionalString("xai_url")
                        let base = url.isEmpty ? "https://api.x.ai/v1" : url
                        return await ModelListFetch.openAIStyleModelIdsOptionalAuth(baseURL: base, apiKey: key)
                    }
                    Toggle("Show in Workspace API Keys", isOn: Binding(
                        get: { doc.isWorkspaceProviderEnabled(id: "xai") },
                        set: { doc.setWorkspaceProviderEnabled(id: "xai", enabled: $0) }
                    ))
                }

                LLMProviderSettingsGroup(doc: doc, expandedIds: $expandedLlmProviderIds, id: "deepseek", title: "DeepSeek") {
                    SecureField("API Key:", text: doc.bindingOptionalStringNull("deepseek_api_key"))
                        .textContentType(.password)
                    TextField("URL:", text: doc.bindingString("deepseek_url", default: "https://api.deepseek.com/v1"))
                    LLMModelField(
                        doc: doc,
                        modelKey: "deepseek_model",
                        defaultModel: "deepseek-chat",
                        seeds: ["deepseek-chat", "deepseek-reasoner"],
                        fetched: $llmFetchOpenAI,
                        isRefreshing: $llmRefreshBusy
                    ) {
                        let key = doc.optionalString("deepseek_api_key")
                        if key.isEmpty {
                            await MainActor.run { llmModelFetchAlert = "Enter your DeepSeek API key first." }
                            return []
                        }
                        let url = doc.optionalString("deepseek_url")
                        let base = url.isEmpty ? "https://api.deepseek.com/v1" : url
                        return await ModelListFetch.openAIStyleModelIdsOptionalAuth(baseURL: base, apiKey: key)
                    }
                    Toggle("Show in Workspace API Keys", isOn: Binding(
                        get: { doc.isWorkspaceProviderEnabled(id: "deepseek") },
                        set: { doc.setWorkspaceProviderEnabled(id: "deepseek", enabled: $0) }
                    ))
                }
            }
            .formStyle(.grouped)
            .padding()
        }
    }

    #if arch(arm64)
    private func pickMLXModelsDirectory() {
        let p = NSOpenPanel()
        p.canChooseFiles = false
        p.canChooseDirectories = true
        p.allowsMultipleSelection = false
        p.prompt = "Choose Folder"
        if p.runModal() == .OK, let url = p.url {
            if CachedMLXHubRepoIds.looksLikeInstalledModel(directory: url) {
                doc.set("mlx_models_directory", value: url.path)
                doc.set("mlx_model", value: CachedMLXHubRepoIds.localRepoId(folderName: url.lastPathComponent))
            } else {
                doc.set("mlx_models_directory", value: url.path)
            }
            Task { await refreshMLXModelsList() }
        }
    }

    private func refreshMLXModelsList() async {
        let path = await MainActor.run { doc.optionalString("mlx_models_directory") }
        let root: URL
        do {
            root = try GrizzyClawPaths.mlxDownloadRoot(userConfiguredPath: path.isEmpty ? nil : path)
        } catch {
            await MainActor.run { llmModelFetchAlert = error.localizedDescription }
            return
        }
        let ids = MLXHubInstalledModels.listRepoIds(downloadRoot: root)
        await MainActor.run {
            llmFetchMLX = ids
            if ids.isEmpty {
                llmModelFetchAlert = "No models found under that folder. Each model needs its own directory with config.json (Hugging Face MLX layout). A folder of raw .mlx weight files is not enough — pick the parent folder that contains org/repo subfolders, or pick one model folder directly."
            }
        }
    }

    private func runMLXPrefetchFromPreferences() async {
        let repo = mlxDownloadRepoID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !repo.isEmpty else {
            await MainActor.run {
                llmModelFetchAlert = "Enter a Hugging Face repo id (e.g. mlx-community/…)."
            }
            return
        }
        await MainActor.run { mlxPrefetchBusy = true }
        defer {
            Task { @MainActor in mlxPrefetchBusy = false }
        }
        do {
            let path = await MainActor.run { doc.optionalString("mlx_models_directory") }
            let rev = await MainActor.run { doc.string("mlx_revision", default: "main") }
            let root = try GrizzyClawPaths.mlxDownloadRoot(userConfiguredPath: path.isEmpty ? nil : path)
            try await MLXModelPrefetch.prefetch(downloadBase: root, modelId: repo, revision: rev) { _ in }
            let ids = MLXHubInstalledModels.listRepoIds(downloadRoot: root)
            await MainActor.run {
                llmFetchMLX = ids
                doc.set("mlx_model", value: repo)
            }
        } catch {
            await MainActor.run { llmModelFetchAlert = error.localizedDescription }
        }
    }
    #endif

    // MARK: - Tab 2 Telegram

    private var telegramTab: some View {
        ScrollView {
            Form {
                SecureField("Bot Token:", text: doc.bindingOptionalStringNull("telegram_bot_token"))
                Text("Get from @BotFather on Telegram").font(.caption).foregroundStyle(.secondary)
                TextField("Webhook URL:", text: doc.bindingOptionalStringNull("telegram_webhook_url"))
                Text("Leave empty for polling mode").font(.caption).foregroundStyle(.secondary)
                TextField("Proxy (optional):", text: doc.bindingOptionalStringNull("telegram_proxy"))
                Text("Config: \(GrizzyClawPaths.configYAML.path)")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                Button("Test Connection") {
                    testTelegram()
                }
                .disabled(telegramTesting)
            }
            .formStyle(.grouped)
            .padding()
        }
    }

    private func testTelegram() {
        let raw = doc.string("telegram_bot_token", default: "")
        guard let token = PreferencesTelegramSanitizer.sanitizeToken(raw), !token.isEmpty else {
            telegramTestMessage = "Please enter a bot token"
            return
        }
        telegramTesting = true
        guard let url = URL(string: "https://api.telegram.org/bot\(token)/getMe") else {
            telegramTesting = false
            telegramTestMessage = "Invalid token URL"
            return
        }
        Task {
            do {
                let (data, resp) = try await URLSession.shared.data(from: url)
                await MainActor.run {
                    telegramTesting = false
                    if let http = resp as? HTTPURLResponse, http.statusCode == 200,
                       let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                       let ok = obj["ok"] as? Bool, ok,
                       let res = obj["result"] as? [String: Any],
                       let user = res["username"] as? String {
                        telegramTestMessage = "Connected successfully as @\(user)"
                    } else {
                        let s = String(data: data, encoding: .utf8) ?? ""
                        telegramTestMessage = "Could not connect: \(s.prefix(300))"
                    }
                }
            } catch {
                await MainActor.run {
                    telegramTesting = false
                    telegramTestMessage = error.localizedDescription
                }
            }
        }
    }

    // MARK: - Tab 3 WhatsApp

    private var whatsappTab: some View {
        ScrollView {
            Form {
                TextField("Session Path:", text: doc.bindingString("whatsapp_session_path", default: "~/.grizzyclaw/whatsapp_session"))
                Text("Directory to store WhatsApp session data (~ expands to home)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("Test Connection") {
                    telegramTestMessage = "WhatsApp session path configured"
                }
            }
            .formStyle(.grouped)
            .padding()
        }
    }

    // MARK: - Tab 4 Appearance

    private var appearanceTab: some View {
        ScrollView {
            Form {
                Section("Theme") {
                    Picker("Color Theme:", selection: themePickerBinding) {
                        Text("Light").tag("Light")
                        Text("Dark").tag("Dark")
                        Text("Auto (System)").tag("Auto (System)")
                        Text("High Contrast Light").tag("High Contrast Light")
                        Text("High Contrast Dark").tag("High Contrast Dark")
                        Text("Nord").tag("Nord")
                        Text("Solarized Light").tag("Solarized Light")
                        Text("Solarized Dark").tag("Solarized Dark")
                        Text("Dracula").tag("Dracula")
                        Text("Monokai").tag("Monokai")
                        Text("Neon").tag("Neon")
                    }
                }
                Section("Typography") {
                    Picker("Font Family:", selection: doc.bindingString("font_family", default: "System Default")) {
                        Text("System Default").tag("System Default")
                        Text("SF Pro").tag("SF Pro")
                        Text("Helvetica").tag("Helvetica")
                        Text("Arial").tag("Arial")
                        Text("Inter").tag("Inter")
                    }
                    Stepper(value: doc.bindingInt("font_size", default: 13), in: 10...20) {
                        Text("Base Font Size: \(doc.int("font_size", default: 13))")
                    }
                }
                Section("UI Density") {
                    Toggle("Enable Compact Mode", isOn: doc.bindingBool("compact_mode", default: false))
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .padding()
        }
    }

    // MARK: - Tab 5 Daemon

    private var daemonTab: some View {
        ScrollView {
            Form {
                Section("Background Daemon") {
                    LabeledContent("Status:", value: daemonStatusText)
                    if !daemonGatewayHint.isEmpty {
                        LabeledContent("Gateway:", value: daemonGatewayHint)
                    }
                    HStack {
                        Button("Start Daemon") {
                            startDaemonCLI()
                        }
                        .disabled(daemonBusy || nativeDaemonRunning || daemonGatewayOK)
                        Button("Stop Daemon") {
                            stopDaemonCLI()
                        }
                        .disabled(daemonBusy || (!daemonSocketPresent && !nativeDaemonRunning))
                        if daemonBusy {
                            ProgressView().controlSize(.small)
                        }
                    }
                    Button("Open daemon log in Finder…") {
                        GrizzyClawShell.revealInFinder(GrizzyClawPaths.daemonStderrLog)
                    }
                    .disabled(!FileManager.default.fileExists(atPath: GrizzyClawPaths.daemonStderrLog.path))
                    Text(
                        "Runs the built-in Swift daemon inside GrizzyClaw (no Python `grizzyclaw` CLI required). "
                            + "Gateway WebSocket, Unix socket, and WebChat start together. "
                            + "WebChat: http://127.0.0.1:\(GrizzyClawRuntimeConstants.webChatHTTPPort)/chat. "
                            + "Gateway: ws://127.0.0.1:\(GrizzyClawRuntimeConstants.gatewayWebSocketPort)."
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    Toggle(
                        "Start native daemon when app launches",
                        isOn: doc.bindingBool("auto_start_native_daemon_at_launch", default: false)
                    )
                    .help("When enabled, GrizzyClaw starts the built-in gateway daemon automatically at launch if it is not already running.")
                }
            }
            .formStyle(.grouped)
            .padding()
        }
    }

    private func refreshDaemonStatus() {
        Task {
            let running = await GrizzyClawNativeDaemonController.shared.isRunning
            let socketPresent = FileManager.default.fileExists(atPath: GrizzyClawPaths.daemonSocket.path)
            let gatewayResult = await GatewaySessionsClient.fetchSessions()
            await MainActor.run {
                nativeDaemonRunning = running
                daemonSocketPresent = socketPresent
                switch gatewayResult {
                case .success(let rows):
                    daemonGatewayOK = true
                    if running {
                        daemonStatusText = "Running"
                    } else {
                        daemonStatusText = "Running (external daemon)"
                    }
                    daemonGatewayHint = "Gateway OK · \(rows.count) session(s) listed"
                case .failure(let err):
                    daemonGatewayOK = false
                    daemonGatewayHint = err.message
                    if socketPresent && !running {
                        daemonStatusText = "Stale socket file"
                        if !daemonGatewayHint.contains("Stop Daemon") {
                            daemonGatewayHint += " — use Stop Daemon to clear, then Start"
                        }
                    } else if running {
                        daemonStatusText = "Running (gateway error)"
                    } else if socketPresent {
                        daemonStatusText = "Socket present (gateway unreachable)"
                    } else {
                        daemonStatusText = "Stopped"
                        daemonGatewayHint = ""
                    }
                }
            }
        }
    }

    private func startDaemonCLI() {
        daemonBusy = true
        daemonGatewayHint = ""
        Task {
            await NativeDaemonLauncher.startDaemon()
            let err = await GrizzyClawNativeDaemonController.shared.lastError
            await MainActor.run {
                daemonBusy = false
                if let err, !err.isEmpty {
                    telegramTestMessage = "Could not start daemon: \(err)"
                }
                refreshDaemonStatus()
            }
        }
    }

    private func stopDaemonCLI() {
        daemonBusy = true
        Task {
            await NativeDaemonLauncher.stopDaemon()
            await MainActor.run {
                daemonBusy = false
                nativeDaemonRunning = false
                daemonSocketPresent = false
                refreshDaemonStatus()
            }
        }
    }

    // MARK: - Tab 6 Prompts

    private var promptsTab: some View {
        ScrollView {
            Form {
                TextEditor(text: doc.bindingString("system_prompt", default: ""))
                    .frame(minHeight: 200)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.3)))
                Text("System Prompt").font(.caption).foregroundStyle(.secondary)
                TextField("Rules File:", text: doc.bindingOptionalStringNull("rules_file"))
                Picker("Agent Tone:", selection: doc.bindingString("agent_tone", default: "")) {
                    Text("(none)").tag("")
                    Text("formal").tag("formal")
                    Text("casual").tag("casual")
                    Text("minimal").tag("minimal")
                }
                Toggle("Enable daily morning brief (summary from memory)", isOn: doc.bindingBool("morning_brief_enabled", default: false))
                TextField("Morning Brief Time:", text: doc.bindingString("morning_brief_time", default: "07:00"))
                Button("Preview") {
                    telegramTestMessage = "System prompt loaded successfully."
                }
            }
            .formStyle(.grouped)
            .padding()
        }
    }

    // MARK: - Tab 7 ClawHub

    private var clawHubTab: some View {
        ClawHubPreferencesView(doc: doc)
    }

    // MARK: - Tab 8 MCP

    private var mcpTab: some View {
        MCPServersPreferencesView(doc: doc, guiChatPrefs: guiChatPrefs)
    }

    // MARK: - Tab 9 Swarm

    private var swarmTab: some View {
        SwarmSetupPreferencesView(workspaceStore: workspaceStore)
    }

    // MARK: - Tab 10 Security

    private var securityTab: some View {
        ScrollView {
            Form {
                Text("⚠️  Changes require restart")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                Section("Security") {
                    SecureField("Secret Key:", text: doc.bindingString("secret_key", default: ""))
                    SecureField("JWT Secret:", text: doc.bindingString("jwt_secret", default: ""))
                    Stepper(value: doc.bindingInt("rate_limit_requests", default: 60), in: 10...1000) {
                        Text("Rate Limit: \(doc.int("rate_limit_requests", default: 60))")
                    }
                    Toggle("Allow shell commands", isOn: doc.bindingBool("exec_commands_enabled", default: false))
                    Toggle("Skip approval for safe commands (ls, df, pwd, whoami, date, etc.)", isOn: doc.bindingBool("exec_safe_commands_skip_approval", default: true))
                    Toggle("Run approved commands in sandbox (restricted PATH)", isOn: doc.bindingBool("exec_sandbox_enabled", default: false))
                    Toggle("Check LLM provider before sending", isOn: doc.bindingBool("pre_send_health_check", default: false))
                }
                Section("Privacy Filter") {
                    Toggle("Enable on-device PII redaction", isOn: doc.bindingBool("privacy_filter_enabled", default: true))
                    Toggle("Redact text before cloud sends", isOn: doc.bindingBool("privacy_filter_redact_before_cloud_send", default: true))
                    Toggle("Fail closed on critical PII", isOn: doc.bindingBool("privacy_filter_fail_closed", default: true))
                }
                Button("Generate New Keys") {
                    doc.set("secret_key", value: Self.randomToken())
                    doc.set("jwt_secret", value: Self.randomToken())
                }
            }
            .formStyle(.grouped)
            .padding()
        }
    }

    // MARK: - Tab 12 Orchestrator

    private var orchestratorTab: some View {
        OrchestratorPreferencesView(workspaceStore: workspaceStore)
    }

    private static func randomToken() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes).base64EncodedString()
    }

    // MARK: - Tab 11 Integrations

    private var integrationsTab: some View {
        ScrollView {
            Form {
                Section("Gateway & Message Queue") {
                    SecureField("Gateway Auth Token:", text: doc.bindingOptionalStringNull("gateway_auth_token"))
                    Stepper(value: doc.bindingInt("gateway_rate_limit_requests", default: 60), in: 10...1000) {
                        Text("Rate limit (req/window): \(doc.int("gateway_rate_limit_requests", default: 60))")
                    }
                    Stepper(value: doc.bindingInt("gateway_rate_limit_window", default: 60), in: 10...3600) {
                        Text("Rate window (seconds): \(doc.int("gateway_rate_limit_window", default: 60))")
                    }
                    Toggle("Enable message queue (serialize per session)", isOn: doc.bindingBool("queue_enabled", default: false))
                    Stepper(value: doc.bindingInt("queue_max_per_session", default: 50), in: 1...1000) {
                        Text("Queue max per session: \(doc.int("queue_max_per_session", default: 50))")
                    }
                }
                Section("Media & Transcription") {
                    Picker("Transcription Provider:", selection: doc.bindingString("transcription_provider", default: "openai")) {
                        Text("openai").tag("openai")
                        Text("local").tag("local")
                    }
                    TextField("Microphone / input device name (optional)", text: doc.bindingOptionalStringNull("input_device_name"))
                    Stepper(value: doc.bindingInt("media_retention_days", default: 7), in: 1...365) {
                        Text("Media Retention (days): \(doc.int("media_retention_days", default: 7))")
                    }
                    Stepper(value: doc.bindingInt("media_max_size_mb", default: 0), in: 0...10_000) {
                        Text("Media max size (MB, 0=unlimited): \(doc.int("media_max_size_mb", default: 0))")
                    }
                }
                Section("Voice (TTS)") {
                    SecureField("ElevenLabs API Key:", text: doc.bindingOptionalStringNull("elevenlabs_api_key"))
                    TextField("Voice ID:", text: doc.bindingString("elevenlabs_voice_id", default: "21m00Tcm4TlvDq8ikWAM"))
                    Picker("TTS Provider:", selection: doc.bindingString("tts_provider", default: "auto")) {
                        Text("auto").tag("auto")
                        Text("elevenlabs").tag("elevenlabs")
                        Text("pyttsx3").tag("pyttsx3")
                        Text("say").tag("say")
                    }
                }
                Section("Gmail Pub/Sub") {
                    TextField("Credentials JSON:", text: doc.bindingOptionalStringNull("gmail_credentials_json"))
                    TextField("Pub/Sub Topic:", text: doc.bindingOptionalStringNull("gmail_pubsub_topic"))
                    TextField("Audience URL:", text: doc.bindingOptionalStringNull("gmail_pubsub_audience"))
                }
                Section("Automation Triggers") {
                    Text(
                        "Automation rules live in the app data folder (triggers.json). "
                            + "Events include message, webhook, schedule, file_change, and git_event."
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    Button("Manage Triggers…") {
                        NotificationCenter.default.post(name: .grizzyOpenTriggersWindow, object: nil)
                    }
                    Button("Reveal triggers.json in Finder…") {
                        GrizzyClawShell.revealInFinder(GrizzyClawPaths.triggersJSON)
                    }
                }
            }
            .formStyle(.grouped)
            .padding()
        }
    }
}

private enum PreferencesTelegramSanitizer {
    static func sanitizeToken(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\n", with: "")
            .replacingOccurrences(of: "\r", with: "")
        if trimmed.isEmpty { return nil }
        let pattern = #"\d+:[A-Za-z0-9_-]{20,}"#
        guard let re = try? NSRegularExpression(pattern: pattern) else { return trimmed }
        let range = NSRange(trimmed.startIndex..., in: trimmed)
        if let m = re.firstMatch(in: trimmed, range: range), let r = Range(m.range, in: trimmed) {
            return String(trimmed[r])
        }
        return trimmed
    }
}
