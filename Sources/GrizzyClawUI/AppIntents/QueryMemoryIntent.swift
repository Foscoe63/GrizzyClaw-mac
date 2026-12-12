import AppIntents
import GrizzyClawCore

/// Search the memory of a GrizzyClaw workspace.
struct QueryMemoryIntent: AppIntent {
    nonisolated(unsafe) static var title: LocalizedStringResource = "Search GrizzyClaw Memory"
    nonisolated(unsafe) static var description = IntentDescription("Search the memory system of a GrizzyClaw workspace for relevant facts.")

    @Parameter(title: "Workspace")
    var workspace: WorkspaceEntity

    @Parameter(title: "Search Query")
    var query: String

    @Parameter(title: "Max Results", default: 5)
    var limit: Int

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let index = try WorkspaceIndexLoader.load(from: GrizzyClawPaths.workspacesJSON)
        guard let ws = index.workspaces.first(where: { $0.id == workspace.id }) else {
            return .result(value: "Workspace not found.")
        }

        let dbURL = ws.memoryDatabaseURL()
        try WorkspaceMemoryDatabase.ensureReady(at: dbURL)

        let results = try HybridMemoryStore.search(
            userId: "shortcuts_user",
            query: query,
            dbURL: dbURL,
            limit: limit
        )

        if results.isEmpty {
            return .result(value: "No memories found for: \(query)")
        }

        let formatted = results.enumerated().map { i, r in
            "\(i + 1). \(r.fact.content) (score: \(String(format: "%.2f", r.score)))"
        }.joined(separator: "\n")

        return .result(value: formatted)
    }

    static var parameterSummary: some ParameterSummary {
        Summary("Search \(\.$workspace) memory for \(\.$query)")
    }
}
