import GrizzyClawAgent
import GrizzyClawCore
import SwiftUI

// MARK: - Data model

/// A single item in the command palette results list.
struct CommandPaletteItem: Identifiable {
    enum Category: String {
        case navigation = "Nav"
        case command = "Cmd"
        case workspace = "Agent"
        case action = "Action"
    }

    let id: String
    let icon: String
    let title: String
    let subtitle: String?
    let category: Category
    let perform: () -> Void
}

// MARK: - Item builder

enum CommandPaletteItemBuilder {
    /// Builds the full palette item list from current app state.
    static func allItems(
        navAction: @escaping (SidebarNav) -> Void,
        slashAction: @escaping (String) -> Void,
        workspaces: [WorkspaceRecord],
        activeWorkspaceId: String?,
        switchWorkspace: @escaping (WorkspaceRecord) -> Void,
        toggleSidebar: @escaping () -> Void,
        newChat: @escaping () -> Void,
        openPreferences: @escaping () -> Void
    ) -> [CommandPaletteItem] {
        var items: [CommandPaletteItem] = []

        // Navigation items
        for nav in SidebarNav.allCases where nav != .settings {
            items.append(CommandPaletteItem(
                id: "nav-\(nav.rawValue)",
                icon: nav.emoji,
                title: nav.title,
                subtitle: nil,
                category: .navigation,
                perform: { navAction(nav) }
            ))
        }

        // Slash commands
        for row in ChatSlashCommands.catalog {
            items.append(CommandPaletteItem(
                id: "slash-\(row.cmd)",
                icon: "terminal",
                title: row.cmd,
                subtitle: row.label,
                category: .command,
                perform: { slashAction(row.cmd) }
            ))
        }

        // Workspaces / agents
        for ws in workspaces {
            let isActive = ws.id == activeWorkspaceId
            items.append(CommandPaletteItem(
                id: "ws-\(ws.id)",
                icon: ws.icon ?? "🤖",
                title: ws.name,
                subtitle: isActive ? "Active" : nil,
                category: .workspace,
                perform: { switchWorkspace(ws) }
            ))
        }

        // Hardcoded actions
        items.append(CommandPaletteItem(
            id: "action-new-chat",
            icon: "plus.bubble",
            title: "New Chat",
            subtitle: "Clear and start fresh",
            category: .action,
            perform: newChat
        ))
        items.append(CommandPaletteItem(
            id: "action-toggle-sidebar",
            icon: "sidebar.left",
            title: "Toggle Sidebar",
            subtitle: nil,
            category: .action,
            perform: toggleSidebar
        ))
        items.append(CommandPaletteItem(
            id: "action-preferences",
            icon: "gearshape",
            title: "Preferences",
            subtitle: "Open settings window",
            category: .action,
            perform: openPreferences
        ))

        return items
    }

    /// Filter items by a search query (case-insensitive substring on title + subtitle).
    static func filter(_ items: [CommandPaletteItem], query: String) -> [CommandPaletteItem] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return items }
        return items.filter { item in
            item.title.lowercased().contains(needle)
                || (item.subtitle?.lowercased().contains(needle) ?? false)
                || item.category.rawValue.lowercased().contains(needle)
        }
    }
}

// MARK: - View

/// Floating command palette overlay — triggered by Cmd+K.
struct CommandPaletteView: View {
    @Binding var isPresented: Bool
    let items: [CommandPaletteItem]

    @State private var query = ""
    @State private var selectedIndex = 0
    @FocusState private var searchFocused: Bool

    @Environment(\.colorScheme) private var colorScheme

    private var filtered: [CommandPaletteItem] {
        let results = CommandPaletteItemBuilder.filter(items, query: query)
        return Array(results.prefix(12))
    }

    var body: some View {
        VStack(spacing: 0) {
            // Search field
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Type a command…", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15))
                    .focused($searchFocused)
                    .onSubmit { executeSelected() }
                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)

            Divider()

            // Results list
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(filtered.enumerated()), id: \.element.id) { index, item in
                            paletteRow(item: item, isSelected: index == selectedIndex)
                                .id(item.id)
                                .onTapGesture {
                                    selectedIndex = index
                                    executeSelected()
                                }
                        }
                        if filtered.isEmpty {
                            Text("No results")
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 20)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .frame(maxHeight: 340)
                .onChange(of: selectedIndex) { _, newIndex in
                    if let item = filtered[safe: newIndex] {
                        proxy.scrollTo(item.id, anchor: .center)
                    }
                }
            }
        }
        .frame(width: 420)
        .background {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(.ultraThinMaterial)
                .shadow(color: .black.opacity(0.25), radius: 20, y: 8)
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(colorScheme == .dark ? Color.white.opacity(0.15) : Color.black.opacity(0.1), lineWidth: 1)
        }
        .onAppear {
            query = ""
            selectedIndex = 0
            searchFocused = true
        }
        .onChange(of: query) { _, _ in
            selectedIndex = 0
        }
        .onKeyPress(.upArrow) {
            if selectedIndex > 0 { selectedIndex -= 1 }
            return .handled
        }
        .onKeyPress(.downArrow) {
            if selectedIndex < filtered.count - 1 { selectedIndex += 1 }
            return .handled
        }
        .onKeyPress(.escape) {
            isPresented = false
            return .handled
        }
    }

    private func paletteRow(item: CommandPaletteItem, isSelected: Bool) -> some View {
        HStack(spacing: 10) {
            paletteIcon(item)
                .frame(width: 24, height: 24)

            VStack(alignment: .leading, spacing: 1) {
                Text(item.title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                    .lineLimit(1)
                if let sub = item.subtitle {
                    Text(sub)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 0)

            Text(item.category.rawValue)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(Color.secondary.opacity(0.12))
                )
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(isSelected ? Color.accentColor.opacity(0.15) : Color.clear)
        )
        .padding(.horizontal, 4)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func paletteIcon(_ item: CommandPaletteItem) -> some View {
        if item.icon.count <= 2, item.icon.unicodeScalars.allSatisfy({ !$0.isASCII || $0.value > 127 }) {
            // Emoji icon
            Text(item.icon)
                .font(.system(size: 16))
        } else {
            // SF Symbol
            Image(systemName: item.icon)
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
        }
    }

    private func executeSelected() {
        guard let item = filtered[safe: selectedIndex] else { return }
        isPresented = false
        item.perform()
    }
}

// MARK: - Safe array subscript

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
