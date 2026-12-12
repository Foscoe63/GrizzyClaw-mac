import GrizzyClawCore
import SwiftUI

/// Parity with Python `ConversationHistoryDialog` (`grizzyclaw/gui/conversation_history_dialog.py`):
/// session summary, hint, **Clear (new chat)** and **Load from disk**, with informational alerts.
/// Extended with archived session listing and full-text search.
public struct ConversationHistoryMainView: View {
    @ObservedObject public var chatSession: ChatSessionModel
    @ObservedObject public var configStore: ConfigStore
    @Binding public var selectedWorkspaceId: String?

    @State private var alertTitle = ""
    @State private var alertMessage = ""
    @State private var showAlert = false

    // Search
    @State private var searchQuery = ""
    @State private var searchHits: [SessionPersistence.SessionSearchHit] = []
    @State private var isSearching = false

    // Archived sessions
    @State private var archivedSessions: [SessionPersistence.ArchivedSession] = []
    @State private var selectedTab: HistoryTab = .sessions

    private enum HistoryTab: String, CaseIterable, Identifiable {
        case sessions
        case search
        var id: String { rawValue }
        var title: String {
            switch self {
            case .sessions: return "Sessions"
            case .search: return "Search"
            }
        }
    }

    public init(
        chatSession: ChatSessionModel,
        configStore: ConfigStore,
        selectedWorkspaceId: Binding<String?>
    ) {
        self.chatSession = chatSession
        self.configStore = configStore
        self._selectedWorkspaceId = selectedWorkspaceId
    }

    private static let dateFmt: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return f
    }()

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Current session summary
            Text(chatSession.sessionSummaryLine)
                .font(.system(size: 14))
                .foregroundStyle(Color(nsColor: .labelColor))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)

            Text("Clear starts a new conversation. Load restores the last saved session from disk.")
                .font(.system(size: 12))
                .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 12) {
                Button("Clear (new chat)") {
                    clearNewChat()
                }

                Button("Load from disk") {
                    loadFromDisk()
                }

                Spacer(minLength: 0)
            }

            Divider()

            // Tabs: Sessions / Search
            Picker("", selection: $selectedTab) {
                ForEach(HistoryTab.allCases) { tab in
                    Text(tab.title).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 260)

            switch selectedTab {
            case .sessions:
                sessionsListView
            case .search:
                searchView
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear { reloadArchivedSessions() }
        .onChange(of: selectedWorkspaceId) { _, _ in reloadArchivedSessions() }
        .alert(alertTitle, isPresented: $showAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(alertMessage)
        }
    }

    // MARK: - Sessions list

    private var sessionsListView: some View {
        Group {
            if archivedSessions.isEmpty {
                Text("No archived sessions found for this workspace.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.top, 20)
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(archivedSessions) { session in
                            sessionRow(session)
                        }
                    }
                }
            }
        }
    }

    private func sessionRow(_ session: SessionPersistence.ArchivedSession) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(Self.dateFmt.string(from: session.date))
                        .font(.system(size: 12, weight: .medium))
                    Text("\(session.messageCount) messages")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if !session.preview.isEmpty {
                    Text(session.preview)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .truncationMode(.tail)
                }
            }
            Spacer()
            Button("Restore") {
                restoreSession(session)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(8)
        .background(Color(nsColor: .controlBackgroundColor))
        .cornerRadius(6)
    }

    // MARK: - Search

    private var searchView: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                TextField("Search across all sessions…", text: $searchQuery)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { performSearch() }

                Button("Search") {
                    performSearch()
                }
                .buttonStyle(.borderedProminent)
                .disabled(searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSearching)
            }

            if isSearching {
                HStack {
                    ProgressView().controlSize(.small)
                    Text("Searching…").font(.caption).foregroundStyle(.secondary)
                }
            } else if !searchQuery.isEmpty, searchHits.isEmpty {
                Text("No results found.")
                    .foregroundStyle(.secondary)
                    .padding(.top, 8)
            }

            if !searchHits.isEmpty {
                Text("\(searchHits.count) result\(searchHits.count == 1 ? "" : "s")")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(searchHits) { hit in
                            searchHitRow(hit)
                        }
                    }
                }
            }
        }
    }

    private func searchHitRow(_ hit: SessionPersistence.SessionSearchHit) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(hit.role == "user" ? "You" : "Assistant")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(hit.role == "user" ? .blue : .green)
                    Text(Self.dateFmt.string(from: hit.session.date))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text("msg \(hit.turnIndex + 1)/\(hit.session.messageCount)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Text(hit.matchSnippet)
                    .font(.system(size: 11))
                    .foregroundStyle(.primary)
                    .lineLimit(3)
                    .textSelection(.enabled)
            }
            Spacer()
            Button("Restore") {
                restoreSession(hit.session)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(8)
        .background(Color(nsColor: .controlBackgroundColor))
        .cornerRadius(6)
    }

    // MARK: - Actions

    private func clearNewChat() {
        chatSession.newChatArchivingPrevious(
            selectedWorkspaceId: selectedWorkspaceId,
            config: configStore.snapshot
        )
        alertTitle = "Cleared"
        alertMessage = "Conversation cleared. You can start a new chat."
        showAlert = true
        reloadArchivedSessions()
    }

    private func loadFromDisk() {
        let loaded = chatSession.reloadSessionFromDiskReturningCount(
            selectedWorkspaceId: selectedWorkspaceId,
            config: configStore.snapshot
        )
        if loaded > 0 {
            alertTitle = "Loaded"
            alertMessage = "Restored \(loaded) message(s) from disk."
        } else {
            alertTitle = "No saved session"
            alertMessage =
                "No saved session was found for this workspace/user yet.\n"
                + "Sessions are auto-saved after each assistant reply."
        }
        showAlert = true
    }

    private func reloadArchivedSessions() {
        guard let wid = selectedWorkspaceId else {
            archivedSessions = []
            return
        }
        archivedSessions = SessionPersistence.listAllSessions(workspaceId: wid)
    }

    private func performSearch() {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, let wid = selectedWorkspaceId else { return }
        isSearching = true
        searchHits = []
        // Run on background thread to avoid blocking UI for large session archives
        let wsId = wid
        _ = Task.detached {
            let results = SessionPersistence.searchSessions(query: query, workspaceId: wsId)
            await MainActor.run {
                searchHits = results
                isSearching = false
            }
        }
    }

    private func restoreSession(_ session: SessionPersistence.ArchivedSession) {
        guard let wid = selectedWorkspaceId else { return }
        do {
            let turns = try SessionPersistence.loadTurnsFromURL(session.url)
            try SessionPersistence.saveTurns(turns, workspaceId: wid)
            SessionPersistence.recordSessionFileModificationDate(workspaceId: wid)
            chatSession.reloadSessionFromDisk(
                selectedWorkspaceId: selectedWorkspaceId,
                config: configStore.snapshot
            )
            alertTitle = "Restored"
            alertMessage = "Loaded \(turns.count) message(s) from \(session.id)."
            showAlert = true
        } catch {
            alertTitle = "Error"
            alertMessage = error.localizedDescription
            showAlert = true
        }
    }
}
