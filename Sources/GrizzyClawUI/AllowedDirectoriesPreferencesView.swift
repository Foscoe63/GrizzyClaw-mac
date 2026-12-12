import AppKit
import GrizzyClawCore
import SwiftUI

/// Preferences → Allowed Directories: manages filesystem paths agents are permitted to read/write.
public struct AllowedDirectoriesPreferencesView: View {
    @ObservedObject var doc: ConfigYamlDocument
    @ObservedObject var configStore: ConfigStore
    @ObservedObject var workspaceStore: WorkspaceStore

    @State private var directories: [String] = []
    @State private var customPathInput: String = ""
    @State private var editingIndex: Int?
    @State private var editingPathInput: String = ""
    @State private var isShowingManualAddSheet: Bool = false
    @State private var errorMessage: String?
    @State private var statusToast: String?

    public init(
        doc: ConfigYamlDocument,
        configStore: ConfigStore,
        workspaceStore: WorkspaceStore
    ) {
        self.doc = doc
        self.configStore = configStore
        self.workspaceStore = workspaceStore
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                headerBanner
                listSection
                quickAddSection
                footerControls
            }
            .padding()
        }
        .onAppear(perform: loadDirectories)
        .alert("Error", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
        .sheet(isPresented: $isShowingManualAddSheet) {
            manualAddSheet
        }
        .sheet(item: Binding(
            get: { editingIndex.map { DirectoryEditTarget(index: $0, path: editingPathInput) } },
            set: { editingIndex = $0?.index }
        )) { target in
            editDirectorySheet(target: target)
        }
    }

    // MARK: - Header Banner

    private var headerBanner: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    Image(systemName: "folder.badge.shield.half.filled")
                        .font(.system(size: 28))
                        .foregroundStyle(Color.accentColor)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Allowed Directories & Agent Access")
                            .font(.headline)
                        Text("Agents, subagents, and tools can only read, write, edit, and create files inside these approved directories.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    VStack(alignment: .trailing, spacing: 4) {
                        Text("\(directories.count) Location\(directories.count == 1 ? "" : "s")")
                            .font(.caption.bold())
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Color.accentColor.opacity(0.12))
                            .foregroundStyle(Color.accentColor)
                            .clipShape(Capsule())

                        if let toast = statusToast {
                            Text(toast)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .transition(.opacity)
                        }
                    }
                }
            }
            .padding(4)
        }
    }

    // MARK: - Directory List Section

    private var listSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Configured Directories")
                        .font(.system(size: 13, weight: .semibold))

                    Spacer()

                    Button {
                        chooseFolderPicker()
                    } label: {
                        Label("Choose Folder…", systemImage: "plus.rectangle.on.folder")
                    }
                    .buttonStyle(.borderedProminent)

                    Button {
                        customPathInput = ""
                        isShowingManualAddSheet = true
                    } label: {
                        Label("Add Path…", systemImage: "square.and.pencil")
                    }
                }

                Divider()

                if directories.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "folder.slash")
                            .font(.system(size: 32))
                            .foregroundStyle(.secondary)
                        Text("No custom directories configured.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Text("Using default sandbox directories: Documents, Downloads, Desktop, and Grizzy User Data.")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        Button("Populate with Defaults") {
                            resetToDefaults()
                        }
                        .padding(.top, 4)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                } else {
                    VStack(spacing: 8) {
                        ForEach(Array(directories.enumerated()), id: \.offset) { index, dirPath in
                            directoryRow(index: index, path: dirPath)
                        }
                    }
                }
            }
            .padding(4)
        }
    }

    // MARK: - Directory Row

    private func directoryRow(index: Int, path: String) -> some View {
        let std = AllowedDirectoriesPolicy.standardizePath(path)
        let exists = FileManager.default.fileExists(atPath: std)
        let isDefault = UserConfigSnapshot.defaultAllowedDirectories.map { AllowedDirectoriesPolicy.standardizePath($0) }.contains(std)

        return HStack(spacing: 12) {
            Image(systemName: iconForPath(std))
                .font(.system(size: 18))
                .foregroundStyle(exists ? Color.accentColor : Color.secondary)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(displayPath(path))
                        .font(.system(size: 13, weight: .medium, design: .monospaced))
                        .lineLimit(1)
                        .truncationMode(.middle)

                    if isDefault {
                        Text("Default")
                            .font(.system(size: 9, weight: .bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.secondary.opacity(0.15))
                            .clipShape(Capsule())
                    }
                }

                HStack(spacing: 8) {
                    Circle()
                        .fill(exists ? Color.green : Color.orange)
                        .frame(width: 6, height: 6)
                    Text(exists ? "Accessible on disk" : "Folder does not exist")
                        .font(.caption2)
                        .foregroundStyle(.secondary)

                    if std != path {
                        Text("(\(std))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }

            Spacer()

            HStack(spacing: 6) {
                Button {
                    openInFinder(path: std)
                } label: {
                    Image(systemName: "folder")
                }
                .help("Reveal in Finder")

                Button {
                    editingIndex = index
                    editingPathInput = path
                } label: {
                    Image(systemName: "pencil")
                }
                .help("Edit directory path")

                Button(role: .destructive) {
                    removeDirectory(at: index)
                } label: {
                    Image(systemName: "trash")
                }
                .help("Remove directory")
            }
            .buttonStyle(.borderless)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color.secondary.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    // MARK: - Quick Add Section

    private var quickAddSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                Text("Quick Add Common Locations")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 8)], spacing: 8) {
                    quickAddButton(label: "Documents", path: ("~/Documents" as NSString).expandingTildeInPath, icon: "doc.text")
                    quickAddButton(label: "Downloads", path: ("~/Downloads" as NSString).expandingTildeInPath, icon: "arrow.down.circle")
                    quickAddButton(label: "Desktop", path: ("~/Desktop" as NSString).expandingTildeInPath, icon: "menubar.dock.rectangle")
                    quickAddButton(label: "Grizzy Data", path: GrizzyClawPaths.userDataDirectory.path, icon: "internaldrive")
                    quickAddButton(label: "Storage Volume", path: "/Volumes/Storage", icon: "externaldrive")
                    if let wsRoot = activeWorkspaceRootPath {
                        quickAddButton(label: "Active Workspace", path: wsRoot, icon: "briefcase")
                    }
                }
            }
            .padding(4)
        }
    }

    private func quickAddButton(label: String, path: String, icon: String) -> some View {
        let std = AllowedDirectoriesPolicy.standardizePath(path)
        let alreadyAdded = directories.map { AllowedDirectoriesPolicy.standardizePath($0) }.contains(std)

        return Button {
            if !alreadyAdded {
                addDirectory(path)
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: alreadyAdded ? "checkmark.circle.fill" : icon)
                    .foregroundStyle(alreadyAdded ? Color.green : Color.accentColor)
                Text(label)
                    .font(.caption)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(alreadyAdded ? Color.secondary.opacity(0.12) : Color.secondary.opacity(0.06))
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .disabled(alreadyAdded)
    }

    // MARK: - Footer Controls

    private var footerControls: some View {
        HStack {
            Button("Reset to Defaults") {
                resetToDefaults()
            }
            .help("Reset to Documents, Downloads, Desktop, and Grizzy user data directory")

            Button("Clear All") {
                clearAll()
            }
            .foregroundStyle(.red)

            Spacer()

            Text("Changes are automatically applied and synchronized across all agents.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Sheets

    private var manualAddSheet: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Add Allowed Directory")
                .font(.headline)

            Text("Enter the full or tilde-prefixed path on your Mac:")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            TextField("/path/to/folder or ~/my-folder", text: $customPathInput)
                .textFieldStyle(.roundedBorder)

            HStack {
                Button("Browse…") {
                    let panel = NSOpenPanel()
                    panel.canChooseFiles = false
                    panel.canChooseDirectories = true
                    panel.allowsMultipleSelection = false
                    panel.prompt = "Select"
                    if panel.runModal() == .OK, let u = panel.url {
                        customPathInput = u.path
                    }
                }

                Spacer()

                Button("Cancel") {
                    isShowingManualAddSheet = false
                }

                Button("Add") {
                    let p = customPathInput.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !p.isEmpty {
                        addDirectory(p)
                        isShowingManualAddSheet = false
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(customPathInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(minWidth: 420)
    }

    private func editDirectorySheet(target: DirectoryEditTarget) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Edit Allowed Directory")
                .font(.headline)

            Text("Modify path:")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            TextField("/path/to/folder", text: $editingPathInput)
                .textFieldStyle(.roundedBorder)

            HStack {
                Button("Browse…") {
                    let panel = NSOpenPanel()
                    panel.canChooseFiles = false
                    panel.canChooseDirectories = true
                    panel.allowsMultipleSelection = false
                    panel.directoryURL = URL(fileURLWithPath: AllowedDirectoriesPolicy.standardizePath(editingPathInput), isDirectory: true)
                    panel.prompt = "Select"
                    if panel.runModal() == .OK, let u = panel.url {
                        editingPathInput = u.path
                    }
                }

                Spacer()

                Button("Cancel") {
                    editingIndex = nil
                }

                Button("Save") {
                    let p = editingPathInput.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !p.isEmpty, target.index < directories.count {
                        updateDirectory(at: target.index, newPath: p)
                        editingIndex = nil
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(editingPathInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(minWidth: 420)
    }

    // MARK: - Logic & Persistence

    private var activeWorkspaceRootPath: String? {
        guard let activeId = workspaceStore.index?.activeWorkspaceId,
              let activeWs = workspaceStore.index?.workspaces.first(where: { $0.id == activeId }) else {
            return nil
        }
        let wf = activeWs.workFolderPath
        return wf.isEmpty ? nil : wf
    }

    private func loadDirectories() {
        let snapDirs = doc.stringArray("allowed_directories")
        if !snapDirs.isEmpty {
            directories = snapDirs
        } else if !configStore.snapshot.allowedDirectories.isEmpty {
            directories = configStore.snapshot.allowedDirectories
        } else {
            directories = UserConfigSnapshot.defaultAllowedDirectories
        }
    }

    private func chooseFolderPicker() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = "Allow Access"
        panel.message = "Select directories that agents are permitted to access"

        if panel.runModal() == .OK {
            for url in panel.urls {
                addDirectory(url.path)
            }
        }
    }

    private func addDirectory(_ rawPath: String) {
        let std = AllowedDirectoriesPolicy.standardizePath(rawPath)
        guard !std.isEmpty else { return }

        // Avoid exact duplicates
        let existingStd = directories.map { AllowedDirectoriesPolicy.standardizePath($0) }
        if existingStd.contains(std) {
            showToast("Directory is already allowed")
            return
        }

        directories.append(rawPath)
        persistDirectories()
        showToast("Added \(URL(fileURLWithPath: std).lastPathComponent)")
    }

    private func updateDirectory(at index: Int, newPath: String) {
        guard index < directories.count else { return }
        directories[index] = newPath
        persistDirectories()
        showToast("Updated directory path")
    }

    private func removeDirectory(at index: Int) {
        guard index < directories.count else { return }
        let removed = directories.remove(at: index)
        persistDirectories()
        showToast("Removed \(URL(fileURLWithPath: AllowedDirectoriesPolicy.standardizePath(removed)).lastPathComponent)")
    }

    private func resetToDefaults() {
        directories = UserConfigSnapshot.defaultAllowedDirectories
        persistDirectories()
        showToast("Reset to default directories")
    }

    private func clearAll() {
        directories = []
        persistDirectories()
        showToast("Cleared all allowed directories")
    }

    private func persistDirectories() {
        doc.setStringArray("allowed_directories", directories)
        do {
            try UserConfigYAMLPatch.setAllowedDirectories(directories)
            configStore.reload()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func openInFinder(path: String) {
        let url = URL(fileURLWithPath: path, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        NSWorkspace.shared.open(url)
    }

    private func displayPath(_ path: String) -> String {
        let home = (("~" as NSString).expandingTildeInPath)
        if path.hasPrefix(home) {
            return "~" + path.dropFirst(home.count)
        }
        return path
    }

    private func iconForPath(_ path: String) -> String {
        let lower = path.lowercased()
        if lower.contains("document") { return "doc.fill" }
        if lower.contains("download") { return "arrow.down.circle.fill" }
        if lower.contains("desktop") { return "menubar.dock.rectangle" }
        if lower.contains("storage") || lower.contains("volume") { return "externaldrive.fill" }
        if lower.contains("grizzy") { return "internaldrive.fill" }
        return "folder.fill"
    }

    private func showToast(_ text: String) {
        withAnimation {
            statusToast = text
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            if statusToast == text {
                withAnimation { statusToast = nil }
            }
        }
    }
}

private struct DirectoryEditTarget: Identifiable {
    let index: Int
    let path: String
    var id: Int { index }
}
