import Foundation

public protocol FolderWatcherRunning: Sendable {
    @MainActor func runWatcher(_ watcher: FolderWatcherRecord, workspaceId: String) async throws -> String
}
