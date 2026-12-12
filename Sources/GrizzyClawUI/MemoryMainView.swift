import AppKit
import GrizzyClawCore
import SwiftUI

/// Parity with Python `MemoryDialog` + hybrid 3-layer memory browser.
struct MemoryMainView: View {
    @ObservedObject var workspaceStore: WorkspaceStore
    var selectedWorkspaceId: String?
    var theme: String

    private let userId = SessionPersistence.defaultUserId

    @State private var summaryText = "Loading..."
    @State private var categoryChoices: [CategoryChoice] = [.init(tag: nil, label: "All (0)")]
    @State private var selectedCategoryTag: String?
    @State private var memories: [MemoryItemRow] = []
    @State private var selectedMemoryId: String?

    @State private var showDeleteConfirm = false
    @State private var showClearConfirm = false
    @State private var pendingDeleteId: String?
    @State private var infoAlertTitle = ""
    @State private var infoAlertMessage = ""
    @State private var showInfoAlert = false

    @State private var showAddSheet = false
    @State private var newMemoryContent = ""
    @State private var newMemoryCategory = "general"

    @State private var showEditSheet = false
    @State private var editingMemoryId: String?
    @State private var editContent = ""
    @State private var editCategory = "general"

    @State private var showRecategorizeSheet = false
    @State private var recatMemoryId: String?
    @State private var newCategory = "general"

    @State private var searchQuery = ""
    @State private var searchResults: [MemoryItemRow] = []
    @State private var showSearchResults = false

    @State private var hybridSearchQuery = ""
    @State private var selectedHybridLayer: MemoryLayer? = nil
    @State private var hybridResults: [MemorySearchResult] = []
    @State private var hybridSummary: MemorySummary = .init()
    @State private var showHybridPanel = false
    @State private var layerFilter: MemoryLayer? = nil
    @State private var memoryPane: MemoryPane = .workspace

    private enum MemoryPane: String, CaseIterable, Identifiable {
        case workspace
        case allWorkspaces
        case dedupe

        var id: String { rawValue }
        var title: String {
            switch self {
            case .workspace: return "This workspace"
            case .allWorkspaces: return "All workspaces"
            case .dedupe: return "Dedupe"
            }
        }
    }

    @Environment(\.colorScheme) private var colorScheme

    private struct CategoryChoice: Identifiable, Hashable {
        let tag: String?
        let label: String
        var id: String { "\(tag ?? "all")-\(label)" }
    }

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

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Picker("Memory view", selection: $memoryPane) {
                ForEach(MemoryPane.allCases) { pane in
                    Text(pane.title).tag(pane)
                }
            }
            .pickerStyle(.segmented)

            if memoryPane == .allWorkspaces {
                CrossWorkspaceMemoryView(
                    workspaceStore: workspaceStore,
                    userId: userId,
                    palette: palette
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else if memoryPane == .dedupe {
                MemoryDedupeView(
                    dbURL: dbURL,
                    userId: userId,
                    palette: palette,
                    onChanged: { refresh() }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
            HStack {
                Text(summaryText)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(palette.fg)
                Spacer()
                TextField("Search memories...", text: $searchQuery)
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.small)
                    .frame(maxWidth: 200)
                if !searchQuery.isEmpty {
                    Button("Search") { performSearch() }
                        .controlSize(.small)
                }
                Button("Hybrid Memory") { refreshHybrid() }
                    .controlSize(.small)
            }

            HStack {
                Text("Category:")
                    .foregroundStyle(palette.fg)
                Picker("", selection: $selectedCategoryTag) {
                    ForEach(categoryChoices) { choice in
                        Text(choice.label).tag(choice.tag as String?)
                    }
                }
                .labelsHidden()
                .frame(width: 220)
                Spacer()
            }

            if showHybridPanel, let url = dbURL {
                hybridSearchPanel(dbURL: url)
            }

            if showSearchResults && !searchResults.isEmpty {
                Text("Search Results (\(searchResults.count))")
                    .font(.headline)
                    .foregroundStyle(palette.fg)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(searchResults.enumerated()), id: \.element.id) { idx, row in
                            memoryRow(row)
                                .padding(.vertical, 8)
                                .padding(.horizontal, 10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(rowBackground(idx: idx, selected: selectedMemoryId == row.id))
                                .contentShape(Rectangle())
                                .onTapGesture { selectedMemoryId = row.id }
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: 200)
                .background(palette.bg)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.border, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if memories.isEmpty {
                        Text("No memories yet. Chat with a durable fact (“I prefer dark mode”, “my name is …”) or type /remember in chat. Open Hybrid Memory to browse identity, pinned, and episode layers.")
                            .font(.system(size: 13))
                            .foregroundStyle(palette.fg.opacity(0.7))
                            .padding(16)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                    ForEach(Array(memories.enumerated()), id: \.element.id) { idx, row in
                        memoryRow(row)
                            .padding(.vertical, 8)
                            .padding(.horizontal, 10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(rowBackground(idx: idx, selected: selectedMemoryId == row.id))
                            .contentShape(Rectangle())
                            .onTapGesture {
                                selectedMemoryId = row.id
                            }
                    }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(palette.bg)
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(palette.border, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 8))

            HStack {
                Button("➕ Add Memory") { showAddSheet = true }
                    .disabled(dbURL == nil)
                Button("✏️ Edit Selected") { editSelectedTapped() }
                    .disabled(selectedMemoryId == nil)
                Button("🏷️ Recategorize") { recategorizeSelectedTapped() }
                    .disabled(selectedMemoryId == nil)
                Button("📌 Pin Selected") { pinSelectedTapped() }
                    .disabled(selectedMemoryId == nil || dbURL == nil)
                Button("🔄 Refresh") { refresh() }
                Button("🗑️ Delete Selected") { deleteSelectedTapped() }
                Button("🚫 Clear All") { showClearConfirm = true }
                Button("Export (JSON)") { exportJSON() }
                Spacer()
            }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.bg)
        .onChange(of: selectedCategoryTag) { _, _ in refreshListOnly() }
        .onChange(of: searchQuery) { _, new in if new.isEmpty { showSearchResults = false; searchResults = [] } }
        .onAppear { refresh() }
        .onChange(of: selectedWorkspaceId) { _, _ in refresh() }
        .alert("Confirm Delete", isPresented: $showDeleteConfirm) {
            Button("Delete", role: .destructive) { performDeleteSelected() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Delete this memory?")
        }
        .alert("Confirm Clear", isPresented: $showClearConfirm) {
            Button("Clear", role: .destructive) { performClearAll() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Clear ALL memories for this user?")
        }
        .alert(infoAlertTitle, isPresented: $showInfoAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(infoAlertMessage)
        }
        .sheet(isPresented: $showAddSheet) { addMemorySheet() }
        .sheet(isPresented: $showEditSheet) { editMemorySheet() }
        .sheet(isPresented: $showRecategorizeSheet) { recategorizeMemorySheet() }
    }

    @ViewBuilder
    private func hybridSearchPanel(dbURL: URL) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                TextField("Search memories...", text: $hybridSearchQuery)
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.small)
                Button("Search") { searchHybrid(dbURL: dbURL) }
                    .controlSize(.small)
                Button("Hide") { showHybridPanel = false }
                    .controlSize(.small)
            }

            Picker("Layer", selection: $selectedHybridLayer) {
                Text("All").tag(nil as MemoryLayer?)
                ForEach(MemoryLayer.allCases, id: \.self) { layer in
                    Text("\(layer.displayName) (\(hybridSummary.byLayer[layer] ?? 0))").tag(layer as MemoryLayer?)
                }
            }
            .controlSize(.small)
            .pickerStyle(.segmented)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(hybridResults.prefix(50).enumerated()), id: \.element.id) { idx, result in
                        hybridResultRow(result)
                            .padding(.vertical, 6)
                            .padding(.horizontal, 10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(rowBackground(idx: idx, selected: false))
                    }
                }
            }
            .frame(height: 220)
            .background(palette.summaryBg)
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.border, lineWidth: 1))
        }
        .padding(.top, 8)
    }

    private func hybridResultRow(_ result: MemorySearchResult) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(result.fact.layer.displayName)
                    .font(.caption2)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(palette.accent.opacity(0.15))
                    .clipShape(Capsule())
                Text(result.fact.category)
                    .font(.caption2)
                    .foregroundStyle(palette.fg.opacity(0.8))
                Spacer()
                Button(result.fact.layer == .pinned ? "Unpin" : "Pin") {
                    pinHybrid(result.fact)
                }
                .controlSize(.mini)
                Text("\(Int(result.score * 100))%")
                    .font(.caption2)
                    .foregroundStyle(palette.fg.opacity(0.6))
            }
            Text(result.fact.content)
                .font(.system(size: 13))
                .foregroundStyle(palette.fg)
                .lineLimit(3)
            Text(result.matchReason)
                .font(.caption2)
                .foregroundStyle(palette.fg.opacity(0.5))
        }
    }

    private func rowBackground(idx: Int, selected: Bool) -> Color {
        if selected {
            return palette.accent.opacity(isDark ? 0.45 : 0.35)
        }
        if idx.isMultiple(of: 2) {
            return isDark ? Color.white.opacity(0.03) : Color.black.opacity(0.02)
        }
        return Color.clear
    }

    private func memoryRow(_ row: MemoryItemRow) -> some View {
        let createdStr = formatListDate(row.createdAt)
        let cat = row.category
        let content = row.content
        let preview = content.count > 120 ? String(content.prefix(120)) + "..." : content
        let line = "\(createdStr) | \(cat) | \(preview)"
        return Text(line)
            .font(.system(size: 13))
            .foregroundStyle(selectedMemoryId == row.id ? Color.white : palette.fg)
            .textSelection(.enabled)
    }

    private func formatListDate(_ d: Date?) -> String {
        guard let d else { return "Unknown" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "MM/dd HH:mm"
        return f.string(from: d)
    }

    private var workspace: WorkspaceRecord? {
        guard let id = selectedWorkspaceId,
              let idx = workspaceStore.index else { return nil }
        return idx.workspaces.first(where: { $0.id == id })
    }

    private var dbURL: URL? {
        workspace?.memoryDatabaseURL()
    }

    private func refresh() {
        guard let url = dbURL, workspace != nil else {
            summaryText = "Select a workspace in the sidebar to load memory."
            memories = []
            categoryChoices = [CategoryChoice(tag: nil, label: "All (0)")]
            return
        }
        do {
            try WorkspaceMemoryDatabase.ensureReady(at: url)
            let s = try WorkspaceMemorySQLite.loadSummary(userId: userId, dbURL: url)
            let hybrid = (try? HybridMemoryStore.summary(userId: userId, dbURL: url)) ?? MemorySummary()
            let total = max(s.totalItems, hybrid.totalFacts)
            let recentCount = s.recentItems.count
            if total == 0 {
                summaryText = "No memories yet · User: \(userId)"
            } else {
                summaryText = "Total Memories: \(total) | Hybrid: \(hybrid.totalFacts) | Recent: \(recentCount) | User: \(userId)"
            }
            var choices: [CategoryChoice] = [CategoryChoice(tag: nil, label: "All (\(total))")]
            var cats = s.categories
            if cats.isEmpty {
                cats = hybrid.byCategory.map { MemoryCategorySummary(name: $0.key, itemCount: $0.value) }
                    .sorted { $0.itemCount > $1.itemCount }
            }
            for c in cats {
                choices.append(CategoryChoice(tag: c.name, label: "\(c.name) (\(c.itemCount))"))
            }
            categoryChoices = choices
            if let cur = selectedCategoryTag, !choices.contains(where: { $0.tag == cur }) {
                selectedCategoryTag = nil
            }
            try refreshListOnlyCore(url: url)
        } catch {
            summaryText = "Error loading memory: \(error.localizedDescription)"
            memories = []
        }
    }

    private func refreshHybrid() {
        guard let url = dbURL else { return }
        do {
            showHybridPanel.toggle()
            if showHybridPanel {
                hybridSummary = try HybridMemoryStore.summary(userId: userId, dbURL: url)
                hybridResults = try HybridMemoryStore.search(userId: userId, query: "", dbURL: url, limit: 20)
            }
        } catch {
            infoAlertTitle = "Hybrid Memory Error"
            infoAlertMessage = error.localizedDescription
            showInfoAlert = true
        }
    }

    private func searchHybrid(dbURL: URL) {
        do {
            hybridResults = try HybridMemoryStore.search(
                userId: userId,
                query: hybridSearchQuery,
                dbURL: dbURL,
                limit: 50,
                layer: layerFilter
            )
        } catch {
            infoAlertTitle = "Search Error"
            infoAlertMessage = error.localizedDescription
            showInfoAlert = true
        }
    }

    private func pinHybrid(_ fact: MemoryFact) {
        guard let url = dbURL else { return }
        do {
            _ = try HybridMemoryStore.pinFact(id: fact.id, dbURL: url, pinned: fact.layer != .pinned)
            refreshHybrid()
        } catch {
            infoAlertTitle = "Error"
            infoAlertMessage = error.localizedDescription
            showInfoAlert = true
        }
    }

    private func refreshListOnly() {
        guard let url = dbURL else { return }
        try? refreshListOnlyCore(url: url)
    }

    private func refreshListOnlyCore(url: URL) throws {
        var items = try WorkspaceMemorySQLite.listMemories(
            userId: userId,
            limit: 50,
            category: selectedCategoryTag,
            dbURL: url
        )
        let hybrid = (try? HybridMemoryStore.listFacts(
            userId: userId,
            dbURL: url,
            category: selectedCategoryTag,
            limit: 50
        )) ?? []
        var seen = Set(items.map(\.id))
        for fact in hybrid where seen.insert(fact.id).inserted {
            items.append(
                MemoryItemRow(
                    id: fact.id,
                    userId: fact.userId,
                    content: fact.content,
                    category: fact.category,
                    createdAt: fact.createdAt
                )
            )
        }
        items.sort { ($0.createdAt ?? .distantPast) > ($1.createdAt ?? .distantPast) }
        memories = Array(items.prefix(50))
        selectedMemoryId = nil
    }

    private func deleteSelectedTapped() {
        guard let id = selectedMemoryId else {
            infoAlertTitle = "No Selection"
            infoAlertMessage = "Select a memory to delete."
            showInfoAlert = true
            return
        }
        pendingDeleteId = id
        showDeleteConfirm = true
    }

    private func performDeleteSelected() {
        guard let id = pendingDeleteId, let url = dbURL else { return }
        pendingDeleteId = nil
        do {
            let ok = try WorkspaceMemorySQLite.deleteMemory(id: id, dbURL: url)
            if ok {
                refresh()
                infoAlertTitle = "Deleted"
                infoAlertMessage = "Memory deleted."
                showInfoAlert = true
            } else {
                infoAlertTitle = "Error"
                infoAlertMessage = "Delete failed."
                showInfoAlert = true
            }
        } catch {
            infoAlertTitle = "Error"
            infoAlertMessage = error.localizedDescription
            showInfoAlert = true
        }
    }

    private func performClearAll() {
        guard let url = dbURL else { return }
        do {
            let n = try WorkspaceMemorySQLite.deleteAllForUser(userId: userId, dbURL: url)
            refresh()
            infoAlertTitle = "Cleared"
            infoAlertMessage = "Cleared \(n) memories."
            showInfoAlert = true
        } catch {
            infoAlertTitle = "Error"
            infoAlertMessage = error.localizedDescription
            showInfoAlert = true
        }
    }

    private func performSearch() {
        guard let url = dbURL, !searchQuery.isEmpty else { return }
        do {
            searchResults = try WorkspaceMemorySQLite.searchMemories(
                userId: userId,
                query: searchQuery,
                limit: 50,
                dbURL: url
            )
            if let hybridHits = try? HybridMemoryStore.search(
                userId: userId,
                query: searchQuery,
                dbURL: url,
                limit: 50
            ) {
                var seen = Set(searchResults.map(\.id))
                for hit in hybridHits where seen.insert(hit.fact.id).inserted {
                    searchResults.append(
                        MemoryItemRow(
                            id: hit.fact.id,
                            userId: hit.fact.userId,
                            content: hit.fact.content,
                            category: hit.fact.category,
                            createdAt: hit.fact.createdAt
                        )
                    )
                }
            }
            showSearchResults = true
        } catch {
            infoAlertTitle = "Search Error"
            infoAlertMessage = error.localizedDescription
            showInfoAlert = true
        }
    }

    private func editSelectedTapped() {
        guard let id = selectedMemoryId else { return }
        guard let memory = memories.first(where: { $0.id == id }) else { return }
        editingMemoryId = id
        editContent = memory.content
        editCategory = memory.category
        showEditSheet = true
    }

    private func performEdit() {
        guard let id = editingMemoryId, let url = dbURL else { return }
        do {
            let ok = try WorkspaceMemorySQLite.updateMemory(id: id, content: editContent, category: editCategory.isEmpty ? nil : editCategory, dbURL: url)
            let hybridOk = (try? HybridMemoryStore.updateFact(
                id: id,
                content: editContent,
                category: editCategory.isEmpty ? nil : editCategory,
                dbURL: url
            )) ?? false
            if ok || hybridOk {
                refresh()
                infoAlertTitle = "Updated"
                infoAlertMessage = "Memory updated."
                showInfoAlert = true
            } else {
                infoAlertTitle = "Error"
                infoAlertMessage = "Update failed."
                showInfoAlert = true
            }
        } catch {
            infoAlertTitle = "Error"
            infoAlertMessage = error.localizedDescription
            showInfoAlert = true
        }
    }

    private func recategorizeSelectedTapped() {
        guard selectedMemoryId != nil else { return }
        recatMemoryId = selectedMemoryId
        showRecategorizeSheet = true
    }

    private func pinSelectedTapped() {
        guard let id = selectedMemoryId, let url = dbURL else { return }
        do {
            if (try HybridMemoryStore.pinFact(id: id, dbURL: url, pinned: true)) {
                refreshHybrid()
                infoAlertTitle = "Pinned"
                infoAlertMessage = "Memory pinned in hybrid store."
                showInfoAlert = true
                return
            }
            guard let row = memories.first(where: { $0.id == id }) else {
                infoAlertTitle = "Pin failed"
                infoAlertMessage = "Select a memory first."
                showInfoAlert = true
                return
            }
            try HybridMemoryStore.storeFact(
                MemoryFact(
                    id: row.id,
                    userId: row.userId,
                    content: row.content,
                    layer: .pinned,
                    category: row.category,
                    workspaceId: selectedWorkspaceId,
                    pinnedAt: Date()
                ),
                dbURL: url
            )
            refreshHybrid()
            infoAlertTitle = "Pinned"
            infoAlertMessage = "Copied into hybrid pinned layer."
            showInfoAlert = true
        } catch {
            infoAlertTitle = "Error"
            infoAlertMessage = error.localizedDescription
            showInfoAlert = true
        }
    }

    private func performRecategorize() {
        guard let id = recatMemoryId, let url = dbURL else { return }
        do {
            let ok = try WorkspaceMemorySQLite.recategorizeMemory(id: id, newCategory: newCategory, dbURL: url)
            if ok {
                refresh()
                infoAlertTitle = "Recategorized"
                infoAlertMessage = "Memory moved to '\(newCategory)'."
                showInfoAlert = true
            } else {
                infoAlertTitle = "Error"
                infoAlertMessage = "Recategorize failed."
                showInfoAlert = true
            }
        } catch {
            infoAlertTitle = "Error"
            infoAlertMessage = error.localizedDescription
            showInfoAlert = true
        }
    }

    private func exportJSON() {
        guard dbURL != nil else { return }
        let panel = NSSavePanel()
        panel.title = "Export memories"
        panel.nameFieldStringValue = "memories.json"
        panel.allowedContentTypes = [.json]
        panel.begin { response in
            guard response == .OK, let dest = panel.url else { return }
            let payload: [String: Any] = [
                "user_id": userId,
                "memories": memories.map { m in
                    [
                        "id": m.id,
                        "user_id": m.userId,
                        "content": m.content,
                        "category": m.category,
                        "created_at": m.createdAt.map { ISO8601DateFormatter().string(from: $0) } as Any,
                    ]
                },
            ]
            do {
                let data = try JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys])
                try data.write(to: dest, options: .atomic)
                DispatchQueue.main.async {
                    infoAlertTitle = "Exported"
                    infoAlertMessage = "Exported \(memories.count) memories to \(dest.path)"
                    showInfoAlert = true
                }
            } catch {
                DispatchQueue.main.async {
                    infoAlertTitle = "Export error"
                    infoAlertMessage = error.localizedDescription
                    showInfoAlert = true
                }
            }
        }
    }

    private func addMemorySheet() -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Add Memory")
                .font(.headline)
            TextField("Memory content", text: $newMemoryContent)
                .textFieldStyle(.roundedBorder)
                .frame(maxHeight: 100)
            TextField("Category", text: $newMemoryCategory)
                .textFieldStyle(.roundedBorder)
            HStack {
                Spacer()
                Button("Cancel") { showAddSheet = false }
                Button("Save") {
                    guard !newMemoryContent.isEmpty else { return }
                    do {
                        guard let ws = workspace else { return }
                        try ConversationMemoryCapture.persistExplicit(
                            content: newMemoryContent,
                            userId: userId,
                            workspace: ws,
                            category: newMemoryCategory.isEmpty ? "general" : newMemoryCategory
                        )
                        newMemoryContent = ""
                        newMemoryCategory = "general"
                        showAddSheet = false
                        refresh()
                    } catch {
                        infoAlertTitle = "Error"
                        infoAlertMessage = error.localizedDescription
                        showInfoAlert = true
                    }
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
    }

    private func editMemorySheet() -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Edit Memory")
                .font(.headline)
            TextField("Memory content", text: $editContent)
                .textFieldStyle(.roundedBorder)
                .frame(maxHeight: 100)
            TextField("Category", text: $editCategory)
                .textFieldStyle(.roundedBorder)
            HStack {
                Spacer()
                Button("Cancel") { showEditSheet = false }
                Button("Save") {
                    performEdit()
                    showEditSheet = false
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
    }

    private func recategorizeMemorySheet() -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Recategorize Memory")
                .font(.headline)
            TextField("New category", text: $newCategory)
                .textFieldStyle(.roundedBorder)
            HStack {
                Spacer()
                Button("Cancel") { showRecategorizeSheet = false }
                Button("Save") {
                    performRecategorize()
                    showRecategorizeSheet = false
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
    }

}
