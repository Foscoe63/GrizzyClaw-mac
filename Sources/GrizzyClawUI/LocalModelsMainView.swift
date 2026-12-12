import AppKit
import Foundation
import GrizzyClawAgent
import GrizzyClawCore
import GrizzyClawMLX
import SwiftUI

/// Local Models management view matching Osaurus: browse curated MLX models, inspect installed weights, check RAM feasibility, and run OpenAI/Ollama compatible inference.
public struct LocalModelsMainView: View {
    @ObservedObject var configStore: ConfigStore
    @ObservedObject var workspaceStore: WorkspaceStore

    @State private var models: [LocalMLXModel] = []
    @State private var searchText = ""
    @State private var selectedTab: ModelTab = .catalog
    @State private var selectedUseCase: ModelUseCase?
    @State private var selectedCompatibility: ModelCompatibility?
    @State private var selectedFamily: String = "All"
    @State private var sortOption: ModelSortOption = .recommended
    @State private var isScanning = false
    @State private var selectedModelForDetail: LocalMLXModel?
    @State private var showImportSheet = false
    @State private var importRepoId = ""
    @State private var importBusy = false
    @State private var importStatus = ""
    @State private var downloadProgressMap: [String: Double] = [:]

    public enum ModelTab: String, CaseIterable, Identifiable {
        case onDevice = "On Device"
        case catalog = "Catalog"

        public var id: String { rawValue }
    }

    public enum ModelSortOption: String, CaseIterable, Identifiable {
        case recommended = "Recommended"
        case nameAsc = "Name (A–Z)"
        case sizeAsc = "Size (Smallest first)"
        case sizeDesc = "Size (Largest first)"
        case contextWindow = "Context Window"

        public var id: String { rawValue }
    }

    public init(configStore: ConfigStore, workspaceStore: WorkspaceStore) {
        self.configStore = configStore
        self.workspaceStore = workspaceStore
    }

    private var activeModelId: String {
        configStore.snapshot.mlxModel
    }

    private var activeProvider: String {
        configStore.snapshot.defaultLlmProvider
    }

    private var filteredModels: [LocalMLXModel] {
        var list = models

        // Tab filter
        switch selectedTab {
        case .onDevice:
            list = list.filter(\.isDownloaded)
        case .catalog:
            break
        }

        // Use case filter
        if let uc = selectedUseCase {
            list = list.filter { $0.useCase == uc }
        }

        // Compatibility filter
        if let comp = selectedCompatibility {
            list = list.filter { $0.compatibility == comp }
        }

        // Family filter
        if selectedFamily != "All" {
            list = list.filter { $0.familyName == selectedFamily }
        }

        // Search text
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !q.isEmpty {
            list = list.filter { m in
                m.id.lowercased().contains(q) ||
                m.name.lowercased().contains(q) ||
                m.description.lowercased().contains(q) ||
                m.tags.contains(where: { $0.lowercased().contains(q) }) ||
                m.familyName.lowercased().contains(q)
            }
        }

        // Sorting
        switch sortOption {
        case .recommended:
            list.sort { (a, b) -> Bool in
                if a.isTopPick != b.isTopPick { return a.isTopPick && !b.isTopPick }
                if a.isDownloaded != b.isDownloaded { return a.isDownloaded && !b.isDownloaded }
                return a.name < b.name
            }
        case .nameAsc:
            list.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case .sizeAsc:
            list.sort { ($0.sizeBytes ?? 0) < ($1.sizeBytes ?? 0) }
        case .sizeDesc:
            list.sort { ($0.sizeBytes ?? 0) > ($1.sizeBytes ?? 0) }
        case .contextWindow:
            list.sort { ($0.contextWindow ?? 0) > ($1.contextWindow ?? 0) }
        }

        return list
    }

    private var familiesList: [String] {
        var set = Set(models.map(\.familyName))
        set.remove("Other")
        return ["All"] + Array(set).sorted() + ["Other"]
    }

    public var body: some View {
        VStack(spacing: 0) {
            headerBanner
            Divider()
            toolbarControls
            Divider()
            mainContentArea
        }
        .sheet(item: $selectedModelForDetail) { model in
            LocalModelDetailSheet(
                model: model,
                configStore: configStore,
                workspaceStore: workspaceStore,
                onRefresh: { refreshModels() }
            )
        }
        .sheet(isPresented: $showImportSheet) {
            importSheetView
        }
        .onAppear {
            refreshModels()
        }
    }

    // MARK: - Header

    private var headerBanner: some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: "internaldrive.fill")
                .font(.system(size: 28))
                .foregroundColor(.accentColor)
                .padding(10)
                .background(Color.accentColor.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 10))

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text("Local Models")
                        .font(.title2.bold())
                    Text("MLX Engine")
                        .font(.caption.bold())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.accentColor.opacity(0.15))
                        .foregroundColor(.accentColor)
                        .clipShape(Capsule())
                }
                Text("On-device Apple Silicon LLMs with OpenAI & Ollama server compatibility (`http://127.0.0.1:\(GrizzyClawRuntimeConstants.controlHTTPPort)/v1`).")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }

            Spacer()

            // System RAM & GPU budget status pill
            HStack(spacing: 12) {
                if !currentConfiguredDirectoryPath.isEmpty {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("Custom Folder")
                            .font(.caption2.bold())
                            .foregroundColor(.secondary)
                        Text(URL(fileURLWithPath: (currentConfiguredDirectoryPath as NSString).expandingTildeInPath).lastPathComponent)
                            .font(.caption.bold())
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.secondary.opacity(0.1))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                }

                VStack(alignment: .trailing, spacing: 3) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(Color.green)
                            .frame(width: 8, height: 8)
                        Text(String(format: "%.0f GB Unified Memory", LocalMLXModelCatalog.physicalRAMGB))
                            .font(.caption.bold())
                    }
                    Text(String(format: "GPU Budget: ~%.0f GB", LocalMLXModelCatalog.safeGPUMemoryBudgetGB))
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color(NSColor.controlBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.primary.opacity(0.08), lineWidth: 1))
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    // MARK: - Toolbar Controls

    private var toolbarControls: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                // Tab Picker
                Picker("", selection: $selectedTab) {
                    ForEach(ModelTab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 200)

                // Search field
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundColor(.secondary)
                    TextField("Search local MLX models…", text: $searchText)
                        .textFieldStyle(.plain)
                    if !searchText.isEmpty {
                        Button {
                            searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundColor(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(Color(NSColor.controlBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.primary.opacity(0.1), lineWidth: 1))

                Spacer()

                // Filter & Sort menus
                Menu {
                    Picker("Use Case", selection: $selectedUseCase) {
                        Text("All Use Cases").tag(nil as ModelUseCase?)
                        Divider()
                        ForEach(ModelUseCase.allCases, id: \.self) { uc in
                            Label(uc.displayName, systemImage: uc.iconName).tag(uc as ModelUseCase?)
                        }
                    }
                    Picker("Hardware Fit", selection: $selectedCompatibility) {
                        Text("All Hardware Fits").tag(nil as ModelCompatibility?)
                        Divider()
                        ForEach(ModelCompatibility.allCases, id: \.self) { comp in
                            Text(comp.displayName).tag(comp as ModelCompatibility?)
                        }
                    }
                    Picker("Family", selection: $selectedFamily) {
                        ForEach(familiesList, id: \.self) { fam in
                            Text(fam).tag(fam)
                        }
                    }
                } label: {
                    Label(filterMenuTitle, systemImage: "line.3.horizontal.decrease.circle")
                }
                .menuStyle(.borderlessButton)
                .frame(width: 110)

                Menu {
                    Picker("Sort By", selection: $sortOption) {
                        ForEach(ModelSortOption.allCases) { opt in
                            Text(opt.rawValue).tag(opt)
                        }
                    }
                } label: {
                    Label(sortOption.rawValue, systemImage: "arrow.up.arrow.down")
                }
                .menuStyle(.borderlessButton)
                .frame(width: 140)

                // Action buttons
                Button {
                    showImportSheet = true
                } label: {
                    Label("Import…", systemImage: "plus")
                }
                .help("Download any model from Hugging Face Hub")

                Menu {
                    Button {
                        chooseCustomModelsDirectory()
                    } label: {
                        Label("Choose Models Folder…", systemImage: "folder.badge.gearshape")
                    }

                    if !currentConfiguredDirectoryPath.isEmpty {
                        Button("Reset to Default Folder") {
                            resetModelsDirectoryToDefault()
                        }
                    }

                    Divider()

                    Button {
                        openModelsFolderInFinder()
                    } label: {
                        Label("Reveal in Finder", systemImage: "folder")
                    }
                } label: {
                    Image(systemName: "folder")
                }
                .menuStyle(.borderlessButton)
                .help("Manage or change MLX models storage location")

                Button {
                    refreshModels()
                } label: {
                    Image(systemName: isScanning ? "arrow.triangle.2.circlepath.circle.fill" : "arrow.triangle.2.circlepath")
                }
                .help("Rescan installed models")
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(Color(NSColor.windowBackgroundColor).opacity(0.5))
    }

    private var filterMenuTitle: String {
        if selectedUseCase != nil || selectedCompatibility != nil || selectedFamily != "All" {
            return "Filtered"
        }
        return "Filter"
    }

    // MARK: - Main Content Area

    private var mainContentArea: some View {
        ScrollView {
            if filteredModels.isEmpty {
                emptyStateView
                    .padding(.top, 60)
            } else {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 310, maximum: 420), spacing: 16)],
                    spacing: 16
                ) {
                    ForEach(filteredModels) { model in
                        LocalModelCardView(
                            model: model,
                            isActive: activeProvider == "mlx" && activeModelId == model.id,
                            downloadProgress: downloadProgressMap[model.id],
                            onSelectActive: { setActiveModel(model) },
                            onOpenDetail: { selectedModelForDetail = model },
                            onDownload: { startDownload(model) }
                        )
                    }
                }
                .padding(20)
            }
        }
    }

    private var emptyStateView: some View {
        VStack(spacing: 12) {
            Image(systemName: selectedTab == .onDevice ? "arrow.down.circle" : "magnifyingglass")
                .font(.system(size: 40))
                .foregroundColor(.secondary)

            Text(selectedTab == .onDevice ? "No Models Downloaded Yet" : "No Models Found")
                .font(.headline)

            Text(selectedTab == .onDevice ? "Switch to the Catalog tab to browse and download MLX models for your Mac." : "Try adjusting your search query or filters.")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)

            if selectedTab == .onDevice {
                Button("Browse Catalog") {
                    selectedTab = .catalog
                }
                .buttonStyle(.borderedProminent)
                .padding(.top, 4)
            }
        }
    }

    // MARK: - Import Sheet

    private var importSheetView: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Import Model from Hugging Face")
                .font(.headline)

            Text("Enter any MLX model repo ID from Hugging Face (e.g. `mlx-community/SmolLM2-1.7B-Instruct-4bit` or `mlx-community/Qwen2.5-Coder-7B-Instruct-4bit`).")
                .font(.subheadline)
                .foregroundColor(.secondary)

            TextField("Repo ID (e.g. mlx-community/...)", text: $importRepoId)
                .textFieldStyle(.roundedBorder)

            if !importStatus.isEmpty {
                Text(importStatus)
                    .font(.caption)
                    .foregroundColor(.accentColor)
            }

            HStack {
                Spacer()
                Button("Cancel") {
                    showImportSheet = false
                    importStatus = ""
                }
                Button("Download") {
                    performImport()
                }
                .buttonStyle(.borderedProminent)
                .disabled(importRepoId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || importBusy)
            }
        }
        .padding(24)
        .frame(width: 480)
    }

    // MARK: - Helpers

    private func refreshModels() {
        isScanning = true
        let configuredDir: URL?
        if !currentConfiguredDirectoryPath.isEmpty {
            let expanded = (currentConfiguredDirectoryPath as NSString).expandingTildeInPath
            configuredDir = URL(fileURLWithPath: expanded, isDirectory: true)
        } else {
            configuredDir = nil
        }
        Task {
            let list = LocalMLXModelCatalog.scanLocalModels(configuredDirectory: configuredDir)
            await MainActor.run {
                self.models = list
                self.isScanning = false
            }
        }
    }

    private func setActiveModel(_ model: LocalMLXModel) {
        try? UserConfigYAMLPatch.setKeys([
            "default_llm_provider": "mlx",
            "mlx_model": model.id,
        ])
        configStore.reload()
        refreshModels()
    }

    private func startDownload(_ model: LocalMLXModel) {
        downloadProgressMap[model.id] = 0.01
        Task {
            do {
                let runner = MLXServerRunner.shared
                try await runner.pullModel(modelId: model.id) { pct, _ in
                    Task { @MainActor in
                        downloadProgressMap[model.id] = pct
                    }
                }
                await MainActor.run {
                    downloadProgressMap.removeValue(forKey: model.id)
                    refreshModels()
                }
            } catch {
                _ = await MainActor.run {
                    downloadProgressMap.removeValue(forKey: model.id)
                }
            }
        }
    }

    private func performImport() {
        let repoId = importRepoId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !repoId.isEmpty else { return }
        importBusy = true
        importStatus = "Starting download for \(repoId)…"
        Task {
            do {
                let runner = MLXServerRunner.shared
                try await runner.pullModel(modelId: repoId) { pct, _ in
                    Task { @MainActor in
                        importStatus = "Downloading… \(Int((pct * 100).rounded()))%"
                    }
                }
                await MainActor.run {
                    importBusy = false
                    showImportSheet = false
                    importRepoId = ""
                    importStatus = ""
                    refreshModels()
                }
            } catch {
                await MainActor.run {
                    importBusy = false
                    importStatus = "Download failed: \(error.localizedDescription)"
                }
            }
        }
    }

    private var currentConfiguredDirectoryPath: String {
        configStore.snapshot.mlxModelsDirectory.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func chooseCustomModelsDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose Folder"
        panel.message = "Select directory where MLX models are stored"
        if !currentConfiguredDirectoryPath.isEmpty {
            panel.directoryURL = URL(fileURLWithPath: (currentConfiguredDirectoryPath as NSString).expandingTildeInPath, isDirectory: true)
        } else {
            panel.directoryURL = GrizzyClawPaths.mlxModelsDirectory
        }

        if panel.runModal() == .OK, let url = panel.url {
            try? UserConfigYAMLPatch.setKeys([
                "mlx_models_directory": url.path
            ])
            configStore.reload()
            refreshModels()
        }
    }

    private func resetModelsDirectoryToDefault() {
        try? UserConfigYAMLPatch.setKeys([
            "mlx_models_directory": ""
        ])
        configStore.reload()
        refreshModels()
    }

    private func openModelsFolderInFinder() {
        let dir: URL
        if !currentConfiguredDirectoryPath.isEmpty {
            let expanded = (currentConfiguredDirectoryPath as NSString).expandingTildeInPath
            dir = URL(fileURLWithPath: expanded, isDirectory: true)
        } else {
            dir = GrizzyClawPaths.mlxModelsDirectory
        }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        NSWorkspace.shared.open(dir)
    }
}

// MARK: - Model Card View

struct LocalModelCardView: View {
    let model: LocalMLXModel
    let isActive: Bool
    let downloadProgress: Double?
    let onSelectActive: () -> Void
    let onOpenDetail: () -> Void
    let onDownload: () -> Void

    @State private var isHovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Card Header
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.name)
                            .font(.system(size: 14, weight: .bold))
                            .lineLimit(1)
                        Text(model.familyName)
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                    }

                    Spacer()

                    // Compatibility Badge
                    compatibilityBadge
                }

                // Tags row
                HStack(spacing: 4) {
                    if let params = model.parameterCount {
                        tagPill(params, color: .purple)
                    }
                    if let quant = model.quantization {
                        tagPill(quant, color: .blue)
                    }
                    if model.isVLM {
                        tagPill("Vision", color: .teal)
                    } else {
                        tagPill(model.useCase.displayName, color: .secondary)
                    }
                }
            }
            .padding(12)
            .background(cardHeaderBackground)

            Divider()

            // Card Body
            VStack(alignment: .leading, spacing: 8) {
                Text(model.description)
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                    .lineLimit(2)
                    .frame(height: 32, alignment: .topLeading)

                HStack {
                    Label(model.formattedSize, systemImage: "internaldrive")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(.secondary)

                    if let ctx = model.contextWindow {
                        Text("•")
                            .foregroundColor(.secondary.opacity(0.5))
                        Text("\(ctx / 1024)K ctx")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(.secondary)
                    }

                    Spacer()

                    Text(model.formattedRAM)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(ramColor)
                }

                // Download progress bar if in progress
                if let pct = downloadProgress {
                    VStack(alignment: .leading, spacing: 2) {
                        ProgressView(value: pct, total: 1.0)
                            .progressViewStyle(.linear)
                        Text("Downloading \(Int((pct * 100).rounded()))%…")
                            .font(.system(size: 9))
                            .foregroundColor(.secondary)
                    }
                }

                // Action Footer
                HStack(spacing: 8) {
                    if model.isDownloaded {
                        if isActive {
                            HStack(spacing: 4) {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundColor(.green)
                                Text("Active Model")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(.green)
                            }
                        } else {
                            Button("Set Active") {
                                onSelectActive()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    } else if downloadProgress == nil {
                        Button("Download") {
                            onDownload()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }

                    Spacer()

                    Button("Details") {
                        onOpenDetail()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundColor(.accentColor)
                }
                .padding(.top, 4)
            }
            .padding(12)
        }
        .background(Color(NSColor.controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(isActive ? Color.green : (isHovering ? Color.accentColor.opacity(0.4) : Color.primary.opacity(0.08)), lineWidth: isActive ? 1.5 : 1)
        )
        .shadow(color: Color.black.opacity(isHovering ? 0.08 : 0.02), radius: 6, x: 0, y: 2)
        .onHover { hovering in
            isHovering = hovering
        }
    }

    private var compatibilityBadge: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(compatColor)
                .frame(width: 6, height: 6)
            Text(model.compatibility.displayName)
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(compatColor)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(compatColor.opacity(0.12))
        .clipShape(Capsule())
    }

    private var compatColor: Color {
        switch model.compatibility {
        case .runsWell: return .green
        case .tight: return .orange
        case .notRecommended: return .red
        case .unknown: return .gray
        }
    }

    private var ramColor: Color {
        switch model.compatibility {
        case .runsWell: return .secondary
        case .tight: return .orange
        case .notRecommended: return .red
        case .unknown: return .secondary
        }
    }

    private var cardHeaderBackground: some View {
        LinearGradient(
            colors: [
                Color.accentColor.opacity(0.06),
                Color.clear,
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    private func tagPill(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 9, weight: .bold))
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(color.opacity(0.12))
            .foregroundColor(color)
            .clipShape(RoundedRectangle(cornerRadius: 4))
    }
}

// MARK: - Model Detail Sheet

struct LocalModelDetailSheet: View {
    let model: LocalMLXModel
    @ObservedObject var configStore: ConfigStore
    @ObservedObject var workspaceStore: WorkspaceStore
    let onRefresh: () -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var testPrompt = "Explain what machine learning is in 2 concise sentences."
    @State private var testOutput = ""
    @State private var isRunningTest = false
    @State private var testError: String?
    @State private var isDeleting = false
    @State private var showDeleteConfirm = false
    @State private var downloadProgress: Double?

    var body: some View {
        VStack(spacing: 0) {
            // Sheet Header
            HStack(spacing: 12) {
                Image(systemName: "cube.transparent.fill")
                    .font(.system(size: 24))
                    .foregroundColor(.accentColor)

                VStack(alignment: .leading, spacing: 2) {
                    Text(model.name)
                        .font(.title3.bold())
                    Text(model.id)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                Spacer()

                Button("Done") {
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // RAM Feasibility Box
                    ramFeasibilityBox

                    // Specifications Grid
                    specificationsGrid

                    // Description & Tags
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Overview")
                            .font(.headline)
                        Text(model.description)
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }

                    // Test Prompt Runner (if downloaded)
                    if model.isDownloaded {
                        testPromptSection
                    }

                    // Actions Bar
                    actionsSection
                }
                .padding(20)
            }
        }
        .frame(width: 580, height: 640)
        .alert("Delete Model Files?", isPresented: $showDeleteConfirm) {
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) {
                deleteModel()
            }
        } message: {
            Text("This will delete the local weight files for '\(model.name)'. You can redownload them later.")
        }
    }

    private var ramFeasibilityBox: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Hardware Fit & Memory")
                    .font(.subheadline.bold())
                Spacer()
                Text(model.compatibility.displayName)
                    .font(.caption.bold())
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(compatColor.opacity(0.15))
                    .foregroundColor(compatColor)
                    .clipShape(Capsule())
            }

            // Progress visual
            VStack(alignment: .leading, spacing: 4) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color.secondary.opacity(0.15))
                            .frame(height: 8)

                        RoundedRectangle(cornerRadius: 4)
                            .fill(compatColor)
                            .frame(width: min(geo.size.width, geo.size.width * CGFloat(model.estimatedRAMGB / max(LocalMLXModelCatalog.physicalRAMGB, 1.0))), height: 8)
                    }
                }
                .frame(height: 8)

                HStack {
                    Text(String(format: "Required: ~%.1f GB", model.estimatedRAMGB))
                        .font(.caption2)
                        .foregroundColor(.secondary)
                    Spacer()
                    Text(String(format: "System RAM: %.0f GB (GPU Budget: %.0f GB)", LocalMLXModelCatalog.physicalRAMGB, LocalMLXModelCatalog.safeGPUMemoryBudgetGB))
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }
        }
        .padding(14)
        .background(Color(NSColor.controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.08), lineWidth: 1))
    }

    private var specificationsGrid: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Specifications")
                .font(.headline)

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                specItem("Architecture", value: model.modelType ?? "MLX LLM")
                specItem("Parameters", value: model.parameterCount ?? "Unknown")
                specItem("Quantization", value: model.quantization ?? "Unquantized")
                specItem("Context Window", value: model.contextWindow.map { "\($0 / 1024)K tokens (\($0))" } ?? "128K")
                specItem("Disk Size", value: model.formattedSize)
                specItem("Status", value: model.isDownloaded ? "Installed on device" : "Available in Catalog")
            }
        }
    }

    private func specItem(_ label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption)
                .foregroundColor(.secondary)
            Text(value)
                .font(.system(size: 13, weight: .medium))
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(NSColor.controlBackgroundColor).opacity(0.6))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private var testPromptSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Test Generation")
                .font(.headline)

            HStack(spacing: 8) {
                TextField("Prompt…", text: $testPrompt)
                    .textFieldStyle(.roundedBorder)

                Button {
                    runTestGeneration()
                } label: {
                    if isRunningTest {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Text("Run")
                    }
                }
                .disabled(isRunningTest || testPrompt.isEmpty)
            }

            if !testOutput.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Output:")
                        .font(.caption.bold())
                        .foregroundColor(.secondary)
                    Text(testOutput)
                        .font(.system(.body, design: .monospaced))
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(NSColor.textBackgroundColor))
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .textSelection(.enabled)
                }
            }

            if let err = testError {
                Text(err)
                    .font(.caption)
                    .foregroundColor(.red)
            }
        }
        .padding(14)
        .background(Color(NSColor.controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private var actionsSection: some View {
        HStack(spacing: 12) {
            if model.isDownloaded {
                Button("Set as Active Model") {
                    try? UserConfigYAMLPatch.setKeys([
                        "default_llm_provider": "mlx",
                        "mlx_model": model.id,
                    ])
                    configStore.reload()
                    dismiss()
                }
                .buttonStyle(.borderedProminent)

                if let dir = model.localDirectory {
                    Button("Reveal in Finder") {
                        NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: dir)
                    }
                }

                Spacer()

                Button("Delete…", role: .destructive) {
                    showDeleteConfirm = true
                }
                .foregroundColor(.red)
            } else {
                Button("Download Model") {
                    downloadModel()
                }
                .buttonStyle(.borderedProminent)

                Spacer()
            }
        }
    }

    private var compatColor: Color {
        switch model.compatibility {
        case .runsWell: return .green
        case .tight: return .orange
        case .notRecommended: return .red
        case .unknown: return .gray
        }
    }

    private func runTestGeneration() {
        isRunningTest = true
        testOutput = ""
        testError = nil
        Task {
            do {
                let runner = MLXServerRunner.shared
                _ = try await runner.streamCompletion(
                    modelId: model.id,
                    messages: [LocalServerMessage(role: "user", content: testPrompt)],
                    temperature: 0.7,
                    maxTokens: 150,
                    systemPrompt: nil,
                    tools: nil
                ) { token in
                    Task { @MainActor in
                        self.testOutput += token
                    }
                }
                await MainActor.run {
                    self.isRunningTest = false
                }
            } catch {
                await MainActor.run {
                    self.testError = error.localizedDescription
                    self.isRunningTest = false
                }
            }
        }
    }

    private func downloadModel() {
        Task {
            do {
                let runner = MLXServerRunner.shared
                try await runner.pullModel(modelId: model.id) { _, _ in }
                await MainActor.run {
                    onRefresh()
                    dismiss()
                }
            } catch {
                await MainActor.run {
                    self.testError = error.localizedDescription
                }
            }
        }
    }

    private func deleteModel() {
        Task {
            let runner = MLXServerRunner.shared
            _ = try? await runner.deleteModel(modelId: model.id)
            await MainActor.run {
                onRefresh()
                dismiss()
            }
        }
    }
}
