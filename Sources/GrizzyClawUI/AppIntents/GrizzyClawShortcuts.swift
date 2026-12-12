import AppIntents

/// Registers GrizzyClaw actions with Shortcuts.app and Siri.
struct GrizzyClawShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: SendPromptIntent(),
            phrases: [
                "Ask \(.applicationName) something",
                "Send a message to \(.applicationName)",
            ],
            shortTitle: "Ask GrizzyClaw",
            systemImageName: "bubble.left.and.text.bubble.right"
        )
        AppShortcut(
            intent: QueryMemoryIntent(),
            phrases: [
                "Search \(.applicationName) memory",
            ],
            shortTitle: "Search Memory",
            systemImageName: "brain"
        )
        AppShortcut(
            intent: SwitchWorkspaceIntent(),
            phrases: [
                "Switch \(.applicationName) to \(\.$workspace)",
            ],
            shortTitle: "Switch Workspace",
            systemImageName: "square.stack.3d.up"
        )
        AppShortcut(
            intent: RunScheduledTaskIntent(),
            phrases: [
                "Run \(.applicationName) task \(\.$task)",
            ],
            shortTitle: "Run Task",
            systemImageName: "clock.arrow.trianglehead.counterclockwise.rotate.90"
        )
    }
}
