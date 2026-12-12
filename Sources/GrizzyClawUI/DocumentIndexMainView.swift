import AppKit
import GrizzyClawCore
import SwiftUI

/// UI for managing RAG document indexing – add folders, trigger indexing, view indexed files.
struct DocumentIndexMainView: View {
    @ObservedObject var workspaceStore: WorkspaceStore
    var selectedWorkspaceId: String?
    var theme: String

    private let userId = SessionPersistence.defaultUserId

    // MARK: - State

    @State private var folders: [DocumentIndexRegistry.Folder] = []
    @State private var entries: [DocumentIndexRegistry.Entry] = []
    @State private var pane: Pane = .folders

    // Indexing progress
    @State private var isIndexing = false
    @State private var indexingFolderId: String?
    @State private var progressCurrent = 0
    @State private var progressTotal = 0
    @State private var progressFile = ""
    @State private var lastResult: DocumentIndexer.IndexResult?

    // Alerts
    @State private var showDeleteFolderConfirm = false
    @State private var pendingDeleteFolderId: String?
    @State private var showClearConfirm = false
    @State private var alertTitle = ""
    @State private var alertMessage = ""
    @State private var showAlert = false

    // Add folder
    @State private var showAddFolder = false

    @Environment(\.colorScheme) private var colorScheme

    // MARK: - Pane enum

    private enum Pane: String, CaseIterable, Identifiable {
        case folders
        case indexed
        var id: String { rawValue }
        var title: String {
            switch self {
            case .folders: return "Folders"
            case .indexed: return "Indexed Files"
            }
        }
    }

    // MARK: - Palette

    private var isDark: Bool {
        AppearanceTheme.isEffectivelyDark(theme: theme, colorScheme: colorScheme)
    }

    private var palette: (bg: Color, fg: Color, summaryBg: Color, border: Color, accent: Color) {
        if isDark {
            return (
                Color(red: 0.12, green: 0.12, blue: 0.12),
                Color.white,
                Color(red: 0.18, green: 0.18, blue: 0.18),
                Color(red: 0.23, green: 0.23, blue: 0.24),
                Color(red: 0.04, green: 0.52, blue: 1.0)
            )
        }
        return (
            Color.white,
            Color(red: 0.11, green: 0.11, blue: 0.12),
            Color(red: 0.96, green: 0.97, blue: 0.98),
            Color(red: 0.90, green: 0.90, blue: 0.92),
            Color(red: 0, green: 0.48, blue: 1)
        )
    }

    // MARK: - Computed

    private var workspace: WorkspaceRecord? {
        guard let id = selectedWorkspaceId,
              let idx = workspaceStore.index else { return nil }
        return idx.workspaces.first(where: { $0.id == id })
    }

    private var dbURL: URL? {
        workspace?.memoryDatabaseURL()
    }

    private var workspaceFolders: [DocumentIndexRegistry.Folder] {
        guard let id = selectedWorkspaceId else { return [] }
        return folders.filter { $0.workspaceId == id }
    }

    // MARK: - Body

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            // Header
            HStack {
                Text("Document Index")
                    .font(.title2).bold()
                    .foregroundColor(palette.fg)
                Spacer()
                if isIndexing {
                    ProgressView()
                        .controlSize(.small)
                    Text("Indexing…")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }

            if workspace == nil {
                noWorkspaceView
            } else {
                Picker("", selection: $pane) {
                    ForEach(Pane.allCases) { p in
                        Text(p.title).tag(p)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 300)

                switch pane {
                case .folders:
                    foldersPane
                case .indexed:
                    indexedFilesPane
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(palette.bg)
        .onAppear { reload() }
        .onChange(of: selectedWorkspaceId) { _, _ in reload() }
        .alert(alertTitle, isPresented: $showAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(alertMessage)
        }
        .alert("Remove Folder?", isPresented: $showDeleteFolderConfirm) {
            Button("Remove", role: .destructive) { confirmDeleteFolder() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This will remove the folder from the index list. Indexed chunks remain in memory until you clear them.")
        }
        .alert("Clear All Indexed Documents?", isPresented: $showClearConfirm) {
            Button("Clear All", role: .destructive) { clearAllEntries() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This will delete all indexed document entries and their chunks from memory for this workspace.")
        }
        .sheet(isPresented: $showAddFolder) {
            AddFolderSheet(
                workspaceId: selectedWorkspaceId ?? "",
                onAdd: { folder in
                    do {
                        try DocumentIndexRegistry.addFolder(folder)
                        reload()
                    } catch {
                        alertTitle = "Error"
                        alertMessage = error.localizedDescription
                        showAlert = true
                    }
                }
            )
        }
    }

    // MARK: - No workspace

    private var noWorkspaceView: some View {
        VStack(spacing: 10) {
            Text("Select a workspace in the sidebar to manage document indexing.")
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Folders pane

    private var foldersPane: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button {
                    showAddFolder = true
                } label: {
                    Label("Add Folder", systemImage: "plus.circle")
                }
                .buttonStyle(.bordered)

                Spacer()

                Button {
                    indexAllFolders()
                } label: {
                    Label("Index All", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.borderedProminent)
                .disabled(isIndexing || workspaceFolders.isEmpty)
            }

            if isIndexing {
                indexingProgressView
            }

            if let result = lastResult {
                resultBanner(result)
            }

            if workspaceFolders.isEmpty {
                Text("No folders registered for indexing. Add a folder to get started.")
                    .foregroundColor(.secondary)
                    .padding(.top, 20)
                    .frame(maxWidth: .infinity, alignment: .center)
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(workspaceFolders) { folder in
                            folderRow(folder)
                        }
                    }
                }
            }
        }
    }

    private func folderRow(_ folder: DocumentIndexRegistry.Folder) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(folder.path)
                    .font(.system(.body, design: .monospaced))
                    .foregroundColor(palette.fg)
                    .lineLimit(1)
                    .truncationMode(.middle)

                HStack(spacing: 8) {
                    Text(folder.recursive ? "Recursive" : "Top-level only")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text("•")
                        .foregroundColor(.secondary)
                    Text("\(folder.includeGlobs.count) include globs")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }

            Spacer()

            Button {
                indexSingleFolder(folder)
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.bordered)
            .disabled(isIndexing)
            .help("Index this folder")

            Button {
                pendingDeleteFolderId = folder.id
                showDeleteFolderConfirm = true
            } label: {
                Image(systemName: "trash")
                    .foregroundColor(.red)
            }
            .buttonStyle(.bordered)
            .help("Remove folder")
        }
        .padding(10)
        .background(palette.summaryBg)
        .cornerRadius(8)
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.border, lineWidth: 1))
    }

    // MARK: - Indexed files pane

    private var indexedFilesPane: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("\(entries.count) indexed file\(entries.count == 1 ? "" : "s")")
                    .foregroundColor(.secondary)
                Spacer()
                Button("Clear All") {
                    showClearConfirm = true
                }
                .buttonStyle(.bordered)
                .disabled(entries.isEmpty)
            }

            if entries.isEmpty {
                Text("No files indexed yet. Add folders and run indexing.")
                    .foregroundColor(.secondary)
                    .padding(.top, 20)
                    .frame(maxWidth: .infinity, alignment: .center)
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(entries, id: \.id) { entry in
                            entryRow(entry)
                        }
                    }
                }
            }
        }
    }

    private func entryRow(_ entry: DocumentIndexRegistry.Entry) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.filePath)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundColor(palette.fg)
                    .lineLimit(1)
                    .truncationMode(.middle)

                HStack(spacing: 8) {
                    Text("\(entry.chunkCount) chunk\(entry.chunkCount == 1 ? "" : "s")")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                    Text(ByteCountFormatter.string(fromByteCount: entry.fileSize, countStyle: .file))
                        .font(.caption2)
                        .foregroundColor(.secondary)
                    Text(String(entry.indexedAt.prefix(10)))
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }
            Spacer()
        }
        .padding(8)
        .background(palette.summaryBg)
        .cornerRadius(6)
    }

    // MARK: - Progress

    private var indexingProgressView: some View {
        VStack(alignment: .leading, spacing: 4) {
            ProgressView(value: progressTotal > 0 ? Double(progressCurrent) : 0,
                         total: progressTotal > 0 ? Double(progressTotal) : 1)
            Text("\(progressCurrent)/\(progressTotal) – \(progressFile)")
                .font(.caption)
                .foregroundColor(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(8)
        .background(palette.summaryBg)
        .cornerRadius(6)
    }

    private func resultBanner(_ result: DocumentIndexer.IndexResult) -> some View {
        HStack(spacing: 12) {
            Image(systemName: result.errors.isEmpty ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundColor(result.errors.isEmpty ? .green : .orange)
            VStack(alignment: .leading, spacing: 2) {
                Text("Indexed \(result.filesIndexed) file\(result.filesIndexed == 1 ? "" : "s"), \(result.chunksCreated) chunk\(result.chunksCreated == 1 ? "" : "s") created, \(result.filesSkipped) skipped")
                    .font(.caption)
                    .foregroundColor(palette.fg)
                if !result.errors.isEmpty {
                    Text("\(result.errors.count) error\(result.errors.count == 1 ? "" : "s"): \(result.errors.first ?? "")")
                        .font(.caption2)
                        .foregroundColor(.orange)
                        .lineLimit(2)
                }
            }
            Spacer()
            Button {
                lastResult = nil
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(.plain)
        }
        .padding(8)
        .background(palette.summaryBg)
        .cornerRadius(6)
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(palette.border, lineWidth: 1))
    }

    // MARK: - Actions

    private func reload() {
        folders = DocumentIndexRegistry.loadFolders()
        guard let url = dbURL, let wsId = selectedWorkspaceId else {
            entries = []
            return
        }
        entries = (try? DocumentIndexRegistry.allEntries(workspaceId: wsId, dbURL: url)) ?? []
    }

    private func confirmDeleteFolder() {
        guard let fid = pendingDeleteFolderId else { return }
        do {
            try DocumentIndexRegistry.removeFolder(id: fid)
            reload()
        } catch {
            alertTitle = "Error"
            alertMessage = error.localizedDescription
            showAlert = true
        }
        pendingDeleteFolderId = nil
    }

    private func clearAllEntries() {
        guard let url = dbURL, let wsId = selectedWorkspaceId else { return }
        do {
            try DocumentIndexRegistry.deleteAllEntries(workspaceId: wsId, dbURL: url)
            reload()
        } catch {
            alertTitle = "Error"
            alertMessage = error.localizedDescription
            showAlert = true
        }
    }

    private func indexAllFolders() {
        guard let url = dbURL else { return }
        isIndexing = true
        lastResult = nil

        let foldersToIndex = workspaceFolders
        let uid = userId
        _ = Task.detached {
            var combined = DocumentIndexer.IndexResult(filesIndexed: 0, filesSkipped: 0, chunksCreated: 0, errors: [])
            for folder in foldersToIndex {
                let result = try DocumentIndexer.indexFolder(
                    folder: folder,
                    dbURL: url,
                    userId: uid,
                    progress: { current, total, file in
                        Task { @MainActor in
                            progressCurrent = current
                            progressTotal = total
                            progressFile = file
                        }
                    }
                )
                combined = DocumentIndexer.IndexResult(
                    filesIndexed: combined.filesIndexed + result.filesIndexed,
                    filesSkipped: combined.filesSkipped + result.filesSkipped,
                    chunksCreated: combined.chunksCreated + result.chunksCreated,
                    errors: combined.errors + result.errors
                )
            }
            await MainActor.run {
                isIndexing = false
                lastResult = combined
                reload()
            }
        }
    }

    private func indexSingleFolder(_ folder: DocumentIndexRegistry.Folder) {
        guard let url = dbURL else { return }
        isIndexing = true
        indexingFolderId = folder.id
        lastResult = nil

        let uid = userId
        _ = Task.detached {
            let result = try DocumentIndexer.indexFolder(
                folder: folder,
                dbURL: url,
                userId: uid,
                progress: { current, total, file in
                    Task { @MainActor in
                        progressCurrent = current
                        progressTotal = total
                        progressFile = file
                    }
                }
            )
            await MainActor.run {
                isIndexing = false
                indexingFolderId = nil
                lastResult = result
                reload()
            }
        }
    }
}

// MARK: - Add Folder Sheet

private struct AddFolderSheet: View {
    let workspaceId: String
    let onAdd: (DocumentIndexRegistry.Folder) -> Void

    @State private var path = ""
    @State private var recursive = true
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Add Folder to Index")
                .font(.headline)

            HStack {
                TextField("Folder path", text: $path)
                    .textFieldStyle(.roundedBorder)

                Button("Browse…") {
                    let panel = NSOpenPanel()
                    panel.canChooseDirectories = true
                    panel.canChooseFiles = false
                    panel.allowsMultipleSelection = false
                    if panel.runModal() == .OK, let url = panel.url {
                        path = url.path
                    }
                }
            }

            Toggle("Recursive (include subdirectories)", isOn: $recursive)

            HStack {
                Spacer()
                Button("Cancel") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button("Add") {
                    let folder = DocumentIndexRegistry.Folder(
                        workspaceId: workspaceId,
                        path: path,
                        recursive: recursive
                    )
                    onAdd(folder)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(path.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 500)
    }
}
