import Foundation

public protocol FolderWatcherRunning: Sendable {
    /// Runs the watcher’s agent turn. `changedPaths` is empty for manual “run once”.
    @MainActor
    func runWatcher(
        _ watcher: FolderWatcherRecord,
        workspaceId: String,
        changedPaths: [String]
    ) async throws -> String
}
