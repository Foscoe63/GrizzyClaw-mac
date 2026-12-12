import AppIntents
import GrizzyClawCore

/// Switch the active GrizzyClaw workspace / agent.
struct SwitchWorkspaceIntent: AppIntent {
    nonisolated(unsafe) static var title: LocalizedStringResource = "Switch GrizzyClaw Workspace"
    nonisolated(unsafe) static var description = IntentDescription("Change the active workspace in GrizzyClaw.")

    @Parameter(title: "Workspace")
    var workspace: WorkspaceEntity

    func perform() async throws -> some IntentResult {
        // Load, mutate, and save the workspaces file to persist the active workspace.
        let url = GrizzyClawPaths.workspacesJSON
        var file = try WorkspaceIndexLoader.loadFile(from: url)
        file.activeWorkspaceId = workspace.id
        let data = try JSONEncoder().encode(file)
        try data.write(to: url, options: .atomic)
        return .result()
    }

    static var parameterSummary: some ParameterSummary {
        Summary("Switch to \(\.$workspace)")
    }
}
