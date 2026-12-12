import AppIntents
import GrizzyClawCore

/// Send a prompt to a GrizzyClaw workspace and get the assistant's response.
struct SendPromptIntent: AppIntent {
    nonisolated(unsafe) static var title: LocalizedStringResource = "Send Prompt to GrizzyClaw"
    nonisolated(unsafe) static var description = IntentDescription("Send a message to a GrizzyClaw workspace agent and receive a response.")

    @Parameter(title: "Workspace")
    var workspace: WorkspaceEntity

    @Parameter(title: "Message")
    var message: String

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let executor = GatewaySessionAgentExecutor()
        let reply = try await executor.handleSessionsSend(
            sessionId: workspace.id,
            userId: "shortcuts_user",
            message: message
        )
        return .result(value: reply)
    }

    static var parameterSummary: some ParameterSummary {
        Summary("Send \(\.$message) to \(\.$workspace)")
    }
}
